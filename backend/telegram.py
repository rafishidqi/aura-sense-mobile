import asyncio
import logging
from datetime import timedelta

import httpx
from sqlalchemy import delete, select, text, update

from .alerts import FRESH_LOCATION, LEASE, alert_for, episode_for, prefs
from .escalation_schema import alerts, attempts, deliveries, invitations, locations, telegram_updates
from .telemetry import iso_utc
from .trusted_contacts import at, contact_for, utc


log = logging.getLogger(__name__)
ACCEPTED = ('api_accepted', 'acknowledged')
MAX_ATTEMPTS = 4


class TelegramFailure(Exception):
    def __init__(self, code, *, retry=None, uncertain=False):
        super().__init__(code)
        self.code, self.retry, self.uncertain = code, retry, uncertain


class _TelegramEndpoint(httpx.AsyncBaseTransport):
    """Keep credentials out of httpx request logging and request URLs seen by callers."""
    def __init__(self, token):
        self.prefix = f'/bot{token}'
        self.transport = httpx.AsyncHTTPTransport()

    async def handle_async_request(self, request):
        safe_url = request.url
        try:
            request.url = safe_url.copy_with(path=self.prefix + safe_url.path)
            return await self.transport.handle_async_request(request)
        finally:
            request.url = safe_url

    async def aclose(self):
        await self.transport.aclose()


class Telegram:
    def __init__(self, token, username=None):
        self.client = httpx.AsyncClient(base_url='https://api.telegram.org',
                                        transport=_TelegramEndpoint(token),
                                        timeout=httpx.Timeout(15, connect=5), follow_redirects=False)
        self.username = username.lower() if username else None
        self.verified = False
        self.identity_lock = asyncio.Lock()
        self.identity_retry_at = 0.0
        self.identity_error = None

    async def ensure_identity(self):
        if self.username and not self.verified:
            async with self.identity_lock:
                if not self.verified:
                    loop = asyncio.get_running_loop()
                    if self.identity_error and loop.time() < self.identity_retry_at:
                        code, retry = self.identity_error
                        raise TelegramFailure(code, retry=retry)
                    try:
                        identity = await self._call('getMe', {})
                        name = identity.get('username') if isinstance(identity, dict) else None
                        if not isinstance(name, str) or name.lower() != self.username:
                            raise TelegramFailure('bot_configuration')
                    except TelegramFailure as error:
                        retry = error.retry or (10 if error.uncertain else None)
                        self.identity_error = (error.code, retry)
                        self.identity_retry_at = loop.time() + max(10, error.retry or 0)
                        raise TelegramFailure(error.code, retry=retry) from None
                    self.verified = True
                    self.identity_error = None

    async def call(self, method, body):
        await self.ensure_identity()
        return await self._call(method, body)

    async def _call(self, method, body):
        try:
            response = await self.client.post(f'/{method}', json=body)
        except (httpx.ConnectTimeout, httpx.ConnectError, httpx.PoolTimeout):
            raise TelegramFailure('connection_unavailable', retry=2) from None
        except httpx.HTTPError:
            raise TelegramFailure('response_unknown', uncertain=True) from None
        try:
            result = response.json()
        except ValueError:
            result = {}
        if not isinstance(result, dict):
            result = {}
        code = result.get('error_code', response.status_code)
        if response.is_success and result.get('ok') is True and 'result' in result:
            return result['result']
        if code == 429 or response.status_code == 429:
            params = result.get('parameters')
            retry = params.get('retry_after') if isinstance(params, dict) else None
            raise TelegramFailure('rate_limited', retry=retry if type(retry) is int and retry > 0 else 5)
        if code in (400, 403):
            raise TelegramFailure('contact_unreachable')
        if code in (401, 404):
            raise TelegramFailure('bot_configuration')
        if code == 409:
            raise TelegramFailure('update_mode_conflict')
        raise TelegramFailure('provider_response_unknown', uncertain=True)

    async def close(self):
        await self.client.aclose()


class TelegramWorker:
    def __init__(self, store, settings, service, episodes, contacts, transport, now):
        self.store, self.settings, self.service = store, settings, service
        self.episodes, self.contacts, self.transport, self.now = episodes, contacts, transport, now
        self.cooldown = None

    def _snapshot(self, db, alert, settings, now):
        if not (settings['location_enabled'] and alert['snapshot_id']):
            return None
        row = db.execute(at(locations, locations.c.id == alert['snapshot_id'],
                            locations.c.device_id == alert['device_id'])).mappings().one_or_none()
        if row and now < utc(row['expires_at']) and now - FRESH_LOCATION <= utc(row['captured_at']) <= now + timedelta(seconds=5):
            return row
        return None

    def _cancel_code(self, db, alert, contact, settings, now):
        if alert['canceled_at']:
            return 'user_canceled'
        if contact['status'] != 'verified' or not contact['chat_id'] or not contact['consented_at']:
            return 'consent_revoked'
        elapsed = now - utc(alert['created_at'])
        if not timedelta(0) <= elapsed <= timedelta(seconds=30 if alert['reason'] == 'auto' else 300):
            return 'request_expired'
        caps = self.service.capabilities(alert['device_id'])
        if alert['reason'] == 'test':
            return None if alert['test_confirmed'] else 'test_not_confirmed'
        if alert['reason'] == 'manual':
            return None if caps['manual_available'] else 'source_blocked'
        episode = episode_for(db, alert['device_id'], alert['episode_id'])
        if (not settings['auto_enabled'] or episode['checkin_state'] != 'elapsed'
                or not self.episodes.fresh(episode, now)):
            return 'telemetry_unqualified'
        if not contact['is_primary'] and (episode['source'] == 'simulation' or not settings['include_secondary']):
            return 'recipient_changed'
        if episode['source'] == 'simulation':
            return None if (alert['test_confirmed'] and episode['test_armed_at']
                            and episode['test_contact_id'] == contact['id']) else 'test_not_confirmed'
        return None if caps['hardware_auto_available'] and (
            episode['presented_at'] or settings['allow_unanswered']) else 'auto_consent_revoked'

    def claim(self, device):
        with self.store.transaction(device) as db:
            now = self.now()
            ids = select(alerts.c.id).where(alerts.c.device_id == device)
            expired = db.execute(at(deliveries, deliveries.c.alert_id.in_(ids),
                                    deliveries.c.dispatch_until <= now)).mappings().all()
            for job in expired:
                if job['state'] in ('dispatching', 'acknowledged'):
                    self._finish(db, job, now, 'uncertain', 'worker_interrupted')
            if self.cooldown and now < self.cooldown:
                return None
            candidates = db.execute(at(
                deliveries, deliveries.c.alert_id.in_(ids), deliveries.c.state == 'queued',
                deliveries.c.next_attempt_at <= now,
            ).order_by(deliveries.c.next_attempt_at, deliveries.c.part.desc(), deliveries.c.id)
                .limit(20).with_for_update(skip_locked=True)).mappings().all()
            settings = prefs(db, device)
            for job in candidates:
                alert = alert_for(db, device, job['alert_id'])
                contact = contact_for(db, device, job['contact_id'])
                code = self._cancel_code(db, alert, contact, settings, now)
                snapshot = self._snapshot(db, alert, settings, now)
                if job['part'] == 'location' and code is None:
                    message = db.execute(at(
                        deliveries, deliveries.c.alert_id == job['alert_id'],
                        deliveries.c.contact_id == job['contact_id'], deliveries.c.part == 'message',
                    )).mappings().one()
                    if not snapshot:
                        code = 'location_unavailable'
                    elif message['state'] == 'queued' or message['state'] == 'dispatching':
                        continue
                    elif message['state'] not in ACCEPTED:
                        code = 'message_not_accepted'
                if code:
                    db.execute(update(deliveries).where(deliveries.c.id == job['id']).values(
                        state='canceled', last_error_code=code))
                    continue
                attempt = job['attempt_count'] + 1
                db.execute(update(deliveries).where(deliveries.c.id == job['id']).values(
                    state='dispatching', attempt_count=attempt, dispatch_until=now + LEASE))
                db.execute(attempts.insert().values(delivery_id=job['id'], number=attempt, started_at=now))
                method, body = self._payload(job, alert, contact, snapshot)
                return job['id'], attempt, method, body
        return None

    @staticmethod
    def _payload(job, alert, contact, snapshot):
        chat = dict(chat_id=contact['chat_id'])
        if job['part'] == 'location':
            return 'sendLocation', {**chat, 'latitude': snapshot['latitude'], 'longitude': snapshot['longitude']}
        when = iso_utc(alert['created_at'])
        if alert['reason'] == 'test' or alert['source'] == 'simulation':
            scenario = 'Fixture check-in AURA-Sense' if alert['reason'] == 'auto' else 'Uji kontak AURA-Sense'
            message = f'[TEST / SIMULASI] {scenario}\nIni adalah permintaan uji dari {contact["inviter_name"]}.'
        else:
            message = ('AURA-Sense — Permintaan pendampingan\n'
                       f'{contact["inviter_name"]} mungkin membutuhkan dukungan. Mohon hubungi untuk menanyakan kondisinya.')
        where = (f"Snapshot {iso_utc(snapshot['captured_at'])}, akurasi ±{snapshot['accuracy_m']:.0f} m. "
                 'Peta dikirim terpisah bila tersedia.' if snapshot else 'Lokasi tidak tersedia.')
        return 'sendMessage', {**chat, 'text': f'{message}\nWaktu permintaan {when}\n{where}',
                               'reply_markup': {'inline_keyboard': [[{
                                   'text': 'Saya akan membantu', 'callback_data': f"ack:{job['id']}"
                               }]]}}

    def _finish(self, db, job, now, outcome, code=None, message_id=None, next_at=None):
        fields = dict(state=outcome, dispatch_until=None, last_error_code=code)
        if job['acknowledged_at']:
            fields.update(state='acknowledged', last_error_code=None)
        if message_id is not None:
            fields.update(provider_message_id=message_id, accepted_at=now)
        if next_at is not None:
            fields['next_attempt_at'] = next_at
        db.execute(update(deliveries).where(deliveries.c.id == job['id']).values(**fields))
        db.execute(update(attempts).where(attempts.c.delivery_id == job['id'],
                                          attempts.c.number == job['attempt_count']).values(
            finished_at=now, outcome=outcome, error_code=code))

    def finish(self, device, delivery_id, attempt, message_id=None, failure=None):
        now = self.now()
        with self.store.transaction(device) as db:
            job = db.execute(at(deliveries, deliveries.c.id == delivery_id)).mappings().one()
            if job['attempt_count'] != attempt or not job['dispatch_until']:
                return
            if failure is None:
                self._finish(db, job, now, 'api_accepted', message_id=message_id)
                return
            if failure.retry is not None:
                wait = max(failure.retry, 2 ** attempt)
                if failure.code == 'rate_limited':
                    # Bound datetime arithmetic while retaining a pause for any realistic retry_after.
                    self.cooldown = now + timedelta(seconds=min(wait, 86400 * 365))
                if attempt < MAX_ATTEMPTS and wait <= 300:
                    self._finish(db, job, now, 'queued', failure.code, next_at=now + timedelta(seconds=wait))
                    return
            self._finish(db, job, now, 'uncertain' if failure.uncertain else 'failed', failure.code)

    async def dispatch(self, device):
        configuration_failure = None
        if isinstance(self.transport, Telegram):
            try:
                await self.transport.ensure_identity()
            except TelegramFailure as error:
                configuration_failure = error
        item = await asyncio.to_thread(self.claim, device)
        if not item:
            return False
        delivery_id, attempt, method, body = item
        try:
            if configuration_failure:
                raise configuration_failure
            result = await self.transport.call(method, body)
            message_id = result.get('message_id') if isinstance(result, dict) else None
            if type(message_id) is not int or not 0 <= message_id < 2**63:
                raise TelegramFailure('provider_response_unknown', uncertain=True)
        except TelegramFailure as failure:
            await asyncio.to_thread(self.finish, device, delivery_id, attempt, failure=failure)
        else:
            await asyncio.to_thread(self.finish, device, delivery_id, attempt, message_id=message_id)
        return True

    def prune(self):
        now = self.now()
        with self.store.lock, self.store.engine.begin() as db:
            db.execute(delete(locations).where(locations.c.expires_at <= now))
            db.execute(delete(invitations).where(invitations.c.expires_at <= now))
            db.execute(delete(telegram_updates).where(telegram_updates.c.processed_at < now - timedelta(days=7)))

    async def run_engine(self):
        last_prune = None
        while True:
            try:
                for device in self.settings.tokens:
                    await asyncio.to_thread(self.episodes.tick, device)
                if last_prune is None or self.now() - last_prune >= timedelta(minutes=1):
                    await asyncio.to_thread(self.prune)
                    last_prune = self.now()
            except Exception:
                log.error('Escalation engine cycle failed')
            await asyncio.sleep(0.5)

    async def run_dispatch(self):
        while True:
            try:
                for device in self.settings.tokens:
                    await self.dispatch(device)
            except Exception:
                log.error('Telegram dispatch cycle failed')
            await asyncio.sleep(0.5)

    async def handle_update(self, payload):
        response = await asyncio.to_thread(self.contacts.process_update, payload)
        if response and self.transport:
            try:
                await self.transport.call(*response)
            except TelegramFailure as error:
                log.info('Telegram interaction reply failed (%s)', error.code)

    def _poll_lock(self):
        db = self.store.engine.connect()
        try:
            if db.dialect.name != 'postgresql':
                return db
            locked = db.scalar(text('SELECT pg_try_advisory_lock(83103202)'))
            db.commit()
            if locked:
                return db
        except Exception:
            db.close()
            raise
        db.close()
        return None

    @staticmethod
    def _poll_unlock(db):
        try:
            if db.dialect.name == 'postgresql':
                db.execute(text('SELECT pg_advisory_unlock(83103202)'))
        finally:
            db.close()

    async def poll(self):
        offset = None
        while True:
            db = None
            try:
                db = await asyncio.to_thread(self._poll_lock)
                if db is not None:
                    while True:
                        options = dict(timeout=8, allowed_updates=['message', 'callback_query'])
                        if offset is not None:
                            options['offset'] = offset
                        updates = await self.transport.call('getUpdates', options)
                        if not isinstance(updates, list):
                            raise TelegramFailure('provider_response_unknown', uncertain=True)
                        for item in updates:
                            if isinstance(item, dict) and type(item.get('update_id')) is int:
                                await self.handle_update(item)
                                offset = item['update_id'] + 1
            except TelegramFailure as error:
                log.info('Telegram polling unavailable (%s)', error.code)
                if error.retry:
                    await asyncio.sleep(min(error.retry, 86400 * 365))
            except Exception:
                log.error('Telegram polling cycle failed')
            finally:
                if db is not None:
                    self._poll_unlock(db)
            await asyncio.sleep(3)
