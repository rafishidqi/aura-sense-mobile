from datetime import timedelta
from uuid import uuid4

from sqlalchemy import insert, update

from .alerts import cancel_auto, episode_for, escalation_timing, prefs
from .escalation_schema import episodes
from .store import Conflict
from .telemetry import iso_utc
from .trusted_contacts import at, utc, verified


GAP = timedelta(seconds=3)
STALE = timedelta(seconds=10)
INFERENCE_AGE = timedelta(seconds=3)
RESET = dict(last_qualified_at=None, qualified_ms=0, checkin_deadline=None, presented_at=None,
             test_armed_at=None, test_contact_id=None)
TERMINAL = ('feeling_better', 'canceled', 'help_requested', 'elapsed', 'unavailable')


def change(db, item, **fields):
    db.execute(update(episodes).where(episodes.c.id == item['id']).values(**fields))


def suspend(db, item, code='telemetry_unqualified'):
    fields = {'state': 'suspended', **RESET}
    if item['checkin_state'] not in TERMINAL:
        fields['checkin_state'] = 'none'
    change(db, item, **fields)
    cancel_auto(db, item['id'], code)


def episode_view(item, now):
    fields = ('id', 'source', 'state', 'checkin_state', 'qualified_ms', 'session_id')
    return {**{key: item[key] for key in fields},
            'opened_at': iso_utc(item['opened_at']), 'server_time': iso_utc(now),
            'checkin_deadline': iso_utc(item['checkin_deadline']) if item['checkin_deadline'] else None,
            'shown': item['presented_at'] is not None, 'test_armed': item['test_armed_at'] is not None}


class Episodes:
    def __init__(self, store, alerts, broker, broker_since, now):
        self.store = store
        self.alerts = alerts
        self.broker = broker
        self.broker_since = broker_since
        self.settings = alerts.settings
        self.now = now

    def _active(self, db, device, source=None):
        stmt = at(episodes, episodes.c.device_id == device, episodes.c.closed_at.is_(None))
        if source:
            stmt = stmt.where(episodes.c.source == source)
        return db.execute(stmt.order_by(episodes.c.opened_at.desc())).mappings().all()

    def permitted(self, device, source):
        caps = self.alerts.capabilities(device)
        return (caps['fixture_available'] if source == 'simulation' else
                caps['hardware_auto_available'] and self.broker(device) is True)

    def ingest(self, db, row, received, proof, session_id):
        device, source = row['device_id'], row['data_source']
        now = self.now()
        items = self._active(db, device, source)
        item = items[0] if items else None
        if (item and received <= utc(item['last_sample_at'])) or not timedelta(0) <= now - received <= STALE:
            return
        handler = row['handler_status']
        if not row['finger_contact'] or handler not in ('CONFIRMED_PANIC', 'UNKNOWN'):
            if item:
                change(db, item, state='resolved', closed_at=received, last_sample_at=received,
                       checkin_state='resolved' if item['checkin_state'] in ('pending', 'none')
                       else item['checkin_state'], checkin_deadline=None)
                cancel_auto(db, item['id'], 'episode_ended')
            return
        if item is None:
            if handler != 'CONFIRMED_PANIC':
                return
            item = dict(id=str(uuid4()), device_id=device, source=source, session_id=session_id,
                        state='suspended', opened_at=received, last_sample_at=received,
                        checkin_state='none', last_sequence=None, last_inference_at=None, **RESET)
            db.execute(insert(episodes).values(**item))
        change(db, item, last_sample_at=received)
        seq, inferred = proof if proof else (None, None)
        broker_since = self.broker_since() if source == 'hardware' else None
        preferences = prefs(db, device) if proof is not None and self.permitted(device, source) else None
        qualified = (
            handler == 'CONFIRMED_PANIC' and row['bpm'] > 0 and row['spo2'] > 0
            and row['bme_temp'] is not None and (row['bme_temp'] != 0 or row['breath_hum'] != 0)
            and proof is not None
            and timedelta(seconds=-1) <= received - inferred <= INFERENCE_AGE
            and now - inferred <= INFERENCE_AGE
            and (item['last_sequence'] is None or seq > item['last_sequence'])
            and (item['last_inference_at'] is None or inferred > utc(item['last_inference_at']))
            and (source == 'simulation' or (broker_since is not None and received >= broker_since))
            and preferences is not None and preferences['auto_enabled']
        )
        if not qualified:
            if item['state'] != 'suspended':
                suspend(db, item)
            return
        previous = item['last_qualified_at']
        elapsed = received - utc(previous) if previous else timedelta(0)
        reset = previous is None or elapsed > GAP or (broker_since is not None and utc(previous) < broker_since)
        duration = 0 if reset else item['qualified_ms'] + int(elapsed.total_seconds() * 1000)
        if reset and previous:
            suspend(db, item, 'telemetry_gap')
        state = item['checkin_state'] if not reset or item['checkin_state'] in TERMINAL else 'none'
        checkin_after, response_time, total = escalation_timing(self.settings.escalation, preferences)
        fields = dict(state='monitoring', last_qualified_at=received, last_sequence=seq,
                      last_inference_at=inferred, qualified_ms=min(duration, total * 1000))
        if state == 'none' and duration >= checkin_after * 1000:
            deadline = (now + timedelta(seconds=response_time) if preferences['panic_duration_minutes'] is None
                        else received + timedelta(milliseconds=max(0, total * 1000 - duration)))
            fields.update(checkin_state='pending', checkin_deadline=deadline)
        change(db, item, **fields)

    def fresh(self, item, now):
        if (item['closed_at'] or item['state'] != 'monitoring' or not item['last_qualified_at']
                or not item['last_inference_at'] or not self.permitted(item['device_id'], item['source'])):
            return False
        if item['source'] == 'hardware':
            since = self.broker_since()
            if since is None or utc(item['last_qualified_at']) < since:
                return False
        return (timedelta(0) <= now - utc(item['last_qualified_at']) <= GAP
                and timedelta(seconds=-1) <= now - utc(item['last_inference_at']) <= INFERENCE_AGE)

    def tick(self, device):
        with self.store.transaction(device) as db:
            now = self.now()
            settings = prefs(db, device)
            _, _, total = escalation_timing(self.settings.escalation, settings)
            for item in self._active(db, device):
                if not settings['auto_enabled'] or not self.fresh(item, now):
                    if item['state'] != 'suspended':
                        suspend(db, item)
                    continue
                if item['checkin_state'] != 'pending' or now < utc(item['checkin_deadline']):
                    continue
                if now - utc(item['checkin_deadline']) > STALE:
                    suspend(db, item, 'deadline_stale')
                    continue
                if settings['panic_duration_minutes'] is not None and item['qualified_ms'] < total * 1000:
                    continue
                simulation = item['source'] == 'simulation'
                if not (simulation or item['presented_at'] or settings['allow_unanswered']):
                    change(db, item, checkin_state='unavailable')
                    continue
                try:
                    self.alerts.request(db, device, reason='auto', key=item['id'], episode=item,
                                        confirmed=bool(simulation and item['test_armed_at']),
                                        ids=[item['test_contact_id']] if simulation and item['test_contact_id'] else None,
                                        simulated=simulation and not item['test_armed_at'])
                except Conflict:
                    change(db, item, checkin_state='unavailable')
                else:
                    change(db, item, checkin_state='elapsed')

    def get_active(self, device):
        with self.store.transaction(device) as db:
            now = self.now()
            active = self._active(db, device)
            current = next((item for item in active if item['checkin_state'] == 'pending'
                            and utc(item['checkin_deadline']) > now and self.fresh(item, now)), None)
            if current:
                return episode_view(current, now)
            if active:
                result = episode_view(active[0], now)
                if result['checkin_state'] == 'pending':
                    result.update(checkin_state='unavailable', checkin_deadline=None)
                return result
            return None

    def checkin(self, device, episode_id, decision, request=None):
        with self.store.transaction(device) as db:
            now = self.now()
            item = episode_for(db, device, episode_id)
            if decision in ('feeling_better', 'canceled'):
                if item['checkin_state'] not in ('none', 'resolved') and not item['closed_at']:
                    change(db, item, checkin_state=decision, checkin_deadline=None, test_armed_at=None,
                           test_contact_id=None)
                    cancel_auto(db, episode_id, 'user_canceled')
            elif decision == 'help_requested':
                # A confirmed user action is independent of sensor availability and deadline.
                alert = self.alerts.request(db, device, reason='manual', episode=item, **request)
                if not item['closed_at']:
                    change(db, item, checkin_state=decision, checkin_deadline=None, test_armed_at=None,
                           test_contact_id=None)
                    cancel_auto(db, episode_id, 'manual_requested')
                return alert
            else:
                if (item['checkin_state'] != 'pending' or utc(item['checkin_deadline']) <= now
                        or not self.fresh(item, now) or not prefs(db, device)['auto_enabled']):
                    raise Conflict('Check-in sudah tidak aktif.')
                if decision == 'arm_test':
                    if item['source'] != 'simulation' or not self.alerts.available:
                        raise Conflict('Aksi TEST hanya tersedia untuk fixture dan bot yang dikonfigurasi.')
                    if not item['test_armed_at']:
                        recipients = verified(db, device)
                        if not recipients:
                            raise Conflict('Tambahkan kontak terverifikasi untuk menerima TEST.')
                        change(db, item, test_armed_at=now, test_contact_id=recipients[0]['id'])
                elif not item['presented_at']:
                    change(db, item, presented_at=now)
            return episode_view(episode_for(db, device, episode_id), now)
