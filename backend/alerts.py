from datetime import timedelta
from uuid import uuid4

from sqlalchemy import delete, insert, select, update

from .escalation_schema import alerts, attempts, contacts, deliveries, episodes, locations, preferences
from .store import Conflict, NotFound
from .telemetry import iso_utc
from .trusted_contacts import at, utc, verified


DEFAULTS = dict(auto_enabled=False, location_enabled=False, allow_unanswered=False,
                include_secondary=False, panic_duration_minutes=None)
FRESH_LOCATION = timedelta(minutes=2)
LEASE = timedelta(seconds=30)
LIMITS = {'manual': 10, 'test': 60, 'auto': 60}


def prefs(db, device):
    row = db.execute(at(preferences, preferences.c.device_id == device)).mappings().one_or_none()
    return {key: row[key] if row else default for key, default in DEFAULTS.items()}


def escalation_timing(config, settings):
    minutes = settings['panic_duration_minutes']
    if minutes is None:
        return config.threshold_s, config.checkin_s, config.threshold_s + config.checkin_s
    total = minutes * 60
    checkin = min(config.checkin_s, total // 2)
    return total - checkin, checkin, total


def cancel_jobs(db, where, code):
    db.execute(update(deliveries).where(where, deliveries.c.state == 'queued').values(
        state='canceled', last_error_code=code))


def cancel_auto(db, episode_id, code):
    cancel_jobs(db, deliveries.c.alert_id.in_(select(alerts.c.id).where(
        alerts.c.reason == 'auto', alerts.c.episode_id == episode_id)), code)


def alert_for(db, device, alert_id):
    alert = db.execute(at(alerts, alerts.c.device_id == device, alerts.c.id == alert_id)).mappings().one_or_none()
    if alert is None:
        raise NotFound('Permintaan bantuan tidak ditemukan.')
    return alert


def episode_for(db, device, episode_id):
    item = db.execute(at(episodes, episodes.c.device_id == device, episodes.c.id == episode_id)).mappings().one_or_none()
    if item is None:
        raise NotFound('Episode tidak ditemukan.')
    return item


def summary(jobs):
    states = {job['state'] for job in jobs if job['part'] == 'message'}
    return next((state for state in (
        'dispatching', 'queued', 'acknowledged', 'uncertain', 'api_accepted', 'failed', 'canceled', 'simulated'
    ) if state in states), 'canceled')


def public_alert(db, alert, detail=False):
    jobs = db.execute(at(deliveries, deliveries.c.alert_id == alert['id'])
                      .order_by(deliveries.c.contact_id, deliveries.c.part)).mappings().all()
    if detail and jobs:
        logs = db.execute(at(attempts, attempts.c.delivery_id.in_([item['id'] for item in jobs]))
                          .order_by(attempts.c.number)).mappings().all()
    else:
        logs = []
    episode_opened = (db.scalar(select(episodes.c.opened_at).where(episodes.c.id == alert['episode_id']))
                      if alert['episode_id'] else None)

    def public_job(job):
        fields = ('id', 'contact_id', 'contact_name', 'part', 'state', 'attempt_count', 'last_error_code')
        return {
            **{key: job[key] for key in fields},
            'accepted_at': iso_utc(job['accepted_at']) if job['accepted_at'] else None,
            'acknowledged_at': iso_utc(job['acknowledged_at']) if job['acknowledged_at'] else None,
            **({'attempts': [
                dict(number=row['number'], started_at=iso_utc(row['started_at']),
                     finished_at=iso_utc(row['finished_at']) if row['finished_at'] else None,
                     outcome=row['outcome'], error_code=row['error_code'])
                for row in logs if row['delivery_id'] == job['id']
            ]} if detail else {}),
        }
    return dict(alert_id=alert['id'], episode_id=alert['episode_id'],
                episode_opened_at=iso_utc(episode_opened) if episode_opened else None,
                source=alert['source'], reason=alert['reason'], state=summary(jobs),
                created_at=iso_utc(alert['created_at']), location_requested=alert['location_requested'],
                deliveries=[public_job(job) for job in jobs])


class Alerts:
    def __init__(self, store, settings, available, now):
        self.store = store
        self.settings = settings
        self.available = available
        self.now = now

    def capabilities(self, device):
        settings = self.settings
        return dict(telegram_ready=self.available,
                    manual_available=self.available and settings.is_hardware(device) and not settings.escalation.demo_mode,
                    hardware_auto_available=self.available and settings.hardware_auto(device),
                    fixture_available=settings.escalation.fixture and settings.demo_device == device,
                    demo_mode=settings.escalation.demo_mode)

    def _settings_view(self, device, values):
        start, checkin, total = escalation_timing(self.settings.escalation, values)
        return {**values, **self.capabilities(device), 'threshold_s': start,
                'checkin_timeout_s': checkin, 'alert_after_s': total}

    def read_preferences(self, device):
        with self.store.transaction(device) as db:
            return self._settings_view(device, prefs(db, device))

    def edit_preferences(self, device, fields):
        caps = self.capabilities(device)
        now = self.now()
        with self.store.transaction(device) as db:
            old = prefs(db, device)
            result = {**old, **fields}
            if fields.get('auto_enabled') and not (caps['hardware_auto_available'] or caps['fixture_available']):
                raise Conflict('Eskalasi otomatis belum tersedia untuk perangkat ini.')
            if fields.get('allow_unanswered') and not (result['auto_enabled'] and caps['hardware_auto_available']):
                raise Conflict('Persetujuan tanpa membuka aplikasi memerlukan otomasi hardware yang terverifikasi.')
            if not result['auto_enabled']:
                result['allow_unanswered'] = False
            if db.scalar(select(preferences.c.device_id).where(preferences.c.device_id == device)):
                db.execute(update(preferences).where(preferences.c.device_id == device).values(**result, updated_at=now))
            else:
                db.execute(insert(preferences).values(device_id=device, updated_at=now, **result))
            if old['location_enabled'] and not result['location_enabled']:
                db.execute(delete(locations).where(locations.c.device_id == device))
                cancel_jobs(db, (deliveries.c.part == 'location') & deliveries.c.alert_id.in_(
                    select(alerts.c.id).where(alerts.c.device_id == device)), 'location_revoked')
            duration_changed = old['panic_duration_minutes'] != result['panic_duration_minutes']
            auto_disabled = old['auto_enabled'] and not result['auto_enabled']
            if auto_disabled or duration_changed:
                db.execute(update(episodes).where(episodes.c.device_id == device, episodes.c.closed_at.is_(None),
                                                   episodes.c.checkin_state.in_(('none', 'pending'))).values(
                    state='suspended', last_qualified_at=None, qualified_ms=0, checkin_state='none',
                    checkin_deadline=None, presented_at=None, test_armed_at=None, test_contact_id=None))
                cancel_jobs(db, deliveries.c.alert_id.in_(select(alerts.c.id).where(
                    alerts.c.device_id == device, alerts.c.reason == 'auto')),
                    'auto_consent_revoked' if auto_disabled else 'panic_duration_changed')
            return self._settings_view(device, result)

    def request(self, db, device, *, reason, key, episode=None, ids=None, location=None,
                include_location=False, confirmed=False, fingerprint='', simulated=False):
        # A reserved prefix prevents a client request from occupying an automatic key.
        stored_key = f'{reason}:{key}'
        old = db.execute(at(alerts, alerts.c.device_id == device,
                            alerts.c.idempotency_key == stored_key)).mappings().one_or_none()
        if old:
            if old['request_fingerprint'] != fingerprint:
                raise Conflict('Kunci permintaan sudah digunakan untuk aksi lain.')
            return public_alert(db, old)
        now = self.now()
        settings = prefs(db, device)
        caps = self.capabilities(device)
        if not caps['telegram_ready'] and not simulated:
            raise Conflict('Telegram belum dikonfigurasi di server.')
        if reason == 'manual' and (not caps['manual_available'] or (episode and episode['source'] != 'hardware')):
            raise Conflict('Perangkat ini hanya mendukung aksi Telegram TEST yang dikonfirmasi.')
        recipients = verified(db, device)
        if ids is not None:
            recipients = [row for row in recipients if row['id'] in ids]
            if len(recipients) != len(ids):
                raise Conflict('Penerima harus kontak terverifikasi untuk perangkat ini.')
        elif reason != 'auto' or not settings['include_secondary'] or episode['source'] == 'simulation':
            recipients = recipients[:1]
        if not recipients:
            raise Conflict('Tambahkan kontak terverifikasi sebelum mengirim bantuan.')
        recent = db.execute(select(deliveries.c.contact_id).join(alerts).where(
            alerts.c.device_id == device, alerts.c.reason == reason,
            alerts.c.created_at > now - timedelta(seconds=LIMITS[reason]),
            deliveries.c.part == 'message', deliveries.c.state.not_in(('canceled', 'simulated')),
            deliveries.c.contact_id.in_([row['id'] for row in recipients]))).scalars().all()
        if reason != 'auto' and recent:
            raise Conflict('Tunggu jeda pengiriman sebelum membuat permintaan baru.')
        recipients = [row for row in recipients if row['id'] not in recent] if not simulated else recipients
        if not recipients:
            raise Conflict('Kontak sedang dalam jeda pengiriman.')
        snapshot_id = None
        if (include_location and settings['location_enabled'] and location
                and now - FRESH_LOCATION <= location['captured_at'] <= now + timedelta(seconds=5)):
            snapshot_id = str(uuid4())
            db.execute(insert(locations).values(
                id=snapshot_id, device_id=device, consented_at=now,
                expires_at=now + timedelta(hours=self.settings.escalation.location_ttl_hours), **location))
        item = dict(id=str(uuid4()), device_id=device, episode_id=episode['id'] if episode else None,
                    idempotency_key=stored_key, request_fingerprint=fingerprint, reason=reason,
                    source=episode['source'] if episode else ('hardware' if self.settings.is_hardware(device) else 'simulation'),
                    created_at=now, snapshot_id=snapshot_id,
                    location_requested=include_location, test_confirmed=confirmed)
        db.execute(insert(alerts).values(**item))
        for recipient in recipients:
            for part in ('message', 'location') if snapshot_id else ('message',):
                db.execute(insert(deliveries).values(
                    id=str(uuid4()), alert_id=item['id'], contact_id=recipient['id'],
                    contact_name=recipient['display_name'], part=part, attempt_count=0,
                    state='simulated' if simulated else 'queued',
                    next_attempt_at=now))
        return public_alert(db, item)

    def history(self, device, limit, offset):
        with self.store.transaction(device) as db:
            rows = db.execute(at(alerts, alerts.c.device_id == device).order_by(
                alerts.c.created_at.desc(), alerts.c.id.desc()).offset(offset).limit(limit + 1)).mappings().all()
            return dict(items=[public_alert(db, row) for row in rows[:limit]],
                        next_offset=offset + limit if len(rows) > limit else None)

    def detail(self, device, alert_id):
        with self.store.transaction(device) as db:
            return public_alert(db, alert_for(db, device, alert_id), detail=True)

    def cancel(self, device, alert_id):
        now = self.now()
        with self.store.transaction(device) as db:
            alert = alert_for(db, device, alert_id)
            db.execute(update(alerts).where(alerts.c.id == alert_id, alerts.c.canceled_at.is_(None)).values(canceled_at=now))
            cancel_jobs(db, deliveries.c.alert_id == alert_id, 'user_canceled')
            if alert['snapshot_id']:
                db.execute(delete(locations).where(locations.c.id == alert['snapshot_id']))
            return public_alert(db, alert)
