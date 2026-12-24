import asyncio
import base64
import logging
import os
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from itertools import count
from threading import Event
from urllib.parse import parse_qs, urlparse
from uuid import uuid4

import httpx
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select

from backend.app import create_app
from backend.collector import Collector
from backend.config import EscalationConfig, Settings, Topic
from backend.escalation_schema import invitations, locations
from backend.migrate import upgrade
from backend.store import Store
from backend.telegram import Telegram, TelegramFailure
from backend.telemetry import inference_proof, iso_utc, normalize


class Clock:
    def __init__(self):
        self.time = datetime(2026, 1, 1, tzinfo=timezone.utc)

    def __call__(self):
        return self.time

    def step(self, seconds=1):
        self.time += timedelta(seconds=seconds)


class Bot:
    def __init__(self):
        self.calls = []
        self.failures = []

    async def call(self, method, body):
        self.calls.append((method, body))
        if self.failures and method == self.failures[0][0]:
            _, error = self.failures.pop(0)
            raise error
        return {'message_id': len(self.calls)}


class Scenario:
    def __init__(self, client, app, bot, clock, device, demo, other):
        self.client, self.app, self.bot, self.clock = client, app, bot, clock
        self.device, self.demo, self.other = device, demo, other
        self.update_base = (uuid4().int % 10**12) * 1000
        self.ids = count(1)

    def request(self, method, path, body=None, *, device=None, token='owner-token'):
        scope = {'device_id': device or self.device}
        payload = {'params': scope} if method in ('GET', 'DELETE') else {'json': {**scope, **(body or {})}}
        return self.client.request(method, f'/v1/{path}', headers={'Authorization': f'Bearer {token}'}, **payload)

    def invite(self, *, device=None, name='Kontak Pribadi'):
        response = self.request('POST', 'trusted-contacts/invitations',
                                dict(display_name=name, inviter_name='Pengguna Demo', phone='+62812345678'),
                                device=device)
        assert response.status_code == 201, response.text
        return response.json()

    def telegram(self, *, chat=123, message=None, data=None, group=False, update_id=None):
        scope = {'type': 'group' if group else 'private', 'id': chat}
        actor = {'id': chat, 'is_bot': False}
        raw = {'update_id': self.update_base + (next(self.ids) if update_id is None else update_id)}
        if message is not None:
            raw['message'] = dict(chat=scope, text=message, **{'from': actor})
        else:
            raw['callback_query'] = dict(id='callback', data=data, message={'chat': scope}, **{'from': actor})
        return self.client.post('/v1/webhooks/telegram', json=raw,
                                headers={'X-Telegram-Bot-Api-Secret-Token': 'x' * 32})

    def start(self, invitation, *, chat=123, group=False):
        token = parse_qs(urlparse(invitation['url']).query)['start'][0]
        assert len(token) == 43
        self.telegram(chat=chat, message=f'/start {token}', group=group)
        return token

    def pair(self, *, device=None, chat=123):
        invitation = self.invite(device=device)
        self.start(invitation, chat=chat)
        button = self.bot.calls[-1][1]['reply_markup']['inline_keyboard'][0][0]['callback_data']
        self.telegram(chat=chat, data=button)
        self.bot.calls.clear()
        return invitation['contact']['id']

    def manual(self, key='manual-0001', **fields):
        return self.request('POST', 'alerts', {'confirmed': True, 'idempotency_key': key, **fields})

    def dispatch(self, *, device=None):
        return self.client.portal.call(self.app.state.telegram.dispatch, device or self.device)

    def sample(self, device, sequence, *, source='simulation', handler='CONFIRMED_PANIC', valid=True, **fields):
        stamp = self.clock()
        contract = 'fixture-v1' if source == 'simulation' else 'inference-v1'
        raw = dict(bpm=85, spo2=98, finger_contact=True, breath_hum=63, bme_temp=31,
                   handler_status=handler, ai_prediction='Acute_Panic', quality_contract=contract,
                   prediction_age_ms=0, inferred_at=iso_utc(stamp), inference_seq=sequence,
                   signal_valid=valid, bme_ok=valid)
        raw.update(fields)
        row = normalize(raw, device, source, 'demo' if source == 'simulation' else 'real', stamp)
        self.client.portal.call(self.app.state.collector.record, row, stamp, inference_proof(raw, contract))

    def active(self, device):
        return self.request('GET', 'episodes/active', device=device).json()['episode']

    def tick(self, device):
        self.app.state.episodes.tick(device)

    def checkin(self, device, item, decision, **body):
        return self.request('POST', f"episodes/{item['id']}/check-in",
                            dict(decision=decision, **body), device=device)


@pytest.fixture
def scenario():
    device, demo, other = (f'{name}-{uuid4().hex}' for name in ('hardware', 'demo', 'other'))
    clock, bot = Clock(), Bot()
    settings = Settings(
        database_url=os.getenv('AURA_TEST_DATABASE_URL', 'sqlite:///:memory:'),
        tokens={device: 'owner-token', demo: 'owner-token', other: 'other-token'},
        topics={'private/aura': Topic(device)},
        demo_device=demo,
        escalation=EscalationConfig(update_mode='webhook', webhook_secret='x' * 32,
                                    fixture=True, threshold_s=2, checkin_s=5),
    )
    app = create_app(settings, transport=bot, now=clock, run_workers=False)
    with TestClient(app) as client:
        yield Scenario(client, app, bot, clock, device, demo, other)


def test_pairing_requires_private_chat_token_and_consent(scenario):
    s = scenario
    assert s.client.post('/v1/webhooks/telegram', json={'update_id': 1}).status_code == 403
    invite = s.invite()
    assert invite['contact']['status'] == 'pending'
    s.start(invite, group=True)
    assert not s.bot.calls
    token = s.start(invite)
    assert 'Pengguna Demo' in s.bot.calls[-1][1]['text']
    button = s.bot.calls[-1][1]['reply_markup']['inline_keyboard'][0][0]['callback_data']
    with s.app.state.store.engine.connect() as db:
        stored = db.scalar(select(invitations.c.token_hash).where(
            invitations.c.contact_id == invite['contact']['id']))
        assert stored != token and len(stored) == 64
    s.telegram(chat=124, message=f'/start {token}')
    assert 'reply_markup' not in s.bot.calls[-1][1]
    s.telegram(chat=124, data=button)
    assert s.request('GET', 'trusted-contacts').json()['items'][0]['status'] == 'pending'
    s.telegram(data=button, update_id=998)
    total = len(s.bot.calls)
    s.telegram(data=button, update_id=998)
    assert len(s.bot.calls) == total
    s.start(invite)
    assert 'reply_markup' not in s.bot.calls[-1][1]
    row = s.request('GET', 'trusted-contacts').json()['items'][0]
    assert row['status'] == 'verified' and row['is_primary'] and 'chat_id' not in row
    pending = s.invite()
    s.clock.step(901)
    s.start(pending, chat=125)
    assert 'reply_markup' not in s.bot.calls[-1][1]
    assert s.request('GET', 'trusted-contacts', device=s.other).status_code == 403
    hidden = s.request('PATCH', f"trusted-contacts/{row['id']}", {'is_primary': True},
                       device=s.other, token='other-token')
    assert hidden.status_code == 404


def test_manual_without_sensor_then_acknowledge_and_scope(scenario):
    s = scenario
    contact = s.pair()
    assert s.manual(confirmed=False).status_code == 403
    response = s.manual(contact_ids=[contact])
    assert response.status_code == 202
    alert = response.json()
    assert alert['state'] == 'queued' and alert['source'] == 'hardware'
    assert s.manual(contact_ids=[contact]).json()['alert_id'] == alert['alert_id']
    assert s.manual(contact_ids=[contact], include_location=True).status_code == 409
    assert s.dispatch()
    method, body = s.bot.calls[-1]
    assert method == 'sendMessage' and 'Lokasi tidak tersedia' in body['text'] and 'BPM' not in body['text']
    assert s.request('GET', f"alerts/{alert['alert_id']}").json()['state'] == 'api_accepted'
    data = body['reply_markup']['inline_keyboard'][0][0]['callback_data']
    s.telegram(chat=124, data=data)
    assert s.request('GET', f"alerts/{alert['alert_id']}").json()['state'] == 'api_accepted'
    s.telegram(data=data)
    acknowledged = s.request('GET', f"alerts/{alert['alert_id']}").json()
    s.clock.step()
    s.telegram(data=data)
    assert s.request('GET', f"alerts/{alert['alert_id']}").json() == acknowledged
    assert acknowledged['state'] == 'acknowledged'
    assert acknowledged['deliveries'][0]['attempts'][0]['outcome'] == 'api_accepted'
    assert s.request('GET', f"alerts/{alert['alert_id']}", device=s.other, token='other-token').status_code == 404
    cancel = s.request('POST', f"alerts/{alert['alert_id']}/cancel").json()
    assert cancel['state'] == 'acknowledged'


def test_cancel_and_stop_revoke_queued_jobs_for_all_subscriptions(scenario):
    s = scenario
    contact = s.pair()
    demo_contact = s.pair(device=s.demo)
    first = s.manual().json()
    assert s.request('POST', f"alerts/{first['alert_id']}/cancel").json()['state'] == 'canceled'
    second = s.manual('manual-0002').json()
    demo = s.request('POST', f'trusted-contacts/{demo_contact}/test',
                     {'confirmed': True, 'idempotency_key': 'test-0001'}, device=s.demo).json()
    s.telegram(message='/stop')
    assert s.request('GET', f"alerts/{second['alert_id']}").json()['state'] == 'canceled'
    assert s.request('GET', f"alerts/{demo['alert_id']}", device=s.demo).json()['state'] == 'canceled'
    assert s.manual('manual-0003', contact_ids=[contact]).status_code == 409
    s.clock.step(8)
    assert not s.dispatch() and not s.dispatch(device=s.demo)


def test_foreground_location_privacy_and_part_outcomes(scenario):
    s = scenario
    s.pair()
    assert s.request('PATCH', 'escalation/settings', {'location_enabled': True}).status_code == 200
    phone = dict(latitude=-6.9, longitude=107.6, accuracy_m=25.0, captured_at=iso_utc(s.clock()))
    manual = s.manual(include_location=True, location=phone)
    assert manual.status_code == 202, manual.text
    assert '107.6' not in manual.text
    s.clock.step(8)
    assert s.dispatch()
    assert s.bot.calls[-1][0] == 'sendMessage' and '25 m' in s.bot.calls[-1][1]['text']
    s.bot.failures.append(('sendLocation', TelegramFailure('contact_unreachable')))
    assert s.dispatch()
    assert s.bot.calls[-1] == ('sendLocation', {'chat_id': 123, 'latitude': -6.9, 'longitude': 107.6})
    assert not s.dispatch()
    detail = s.request('GET', f"alerts/{manual.json()['alert_id']}").json()
    assert {job['part']: job['state'] for job in detail['deliveries']} == {
        'message': 'api_accepted', 'location': 'failed'}
    s.clock.step(11)
    fresh = {**phone, 'captured_at': iso_utc(s.clock())}
    pending = s.manual('manual-0002', include_location=True, location=fresh).json()
    s.request('PATCH', 'escalation/settings', {'location_enabled': False})
    with s.app.state.store.engine.connect() as db:
        assert not db.scalar(select(func.count()).select_from(locations).where(locations.c.device_id == s.device))
    s.clock.step(8)
    assert s.dispatch() and not s.dispatch()
    assert s.request('GET', f"alerts/{pending['alert_id']}").json()['state'] == 'api_accepted'
    assert 'Lokasi tidak tersedia' in s.bot.calls[-1][1]['text']
    s.clock.step(300)
    s.request('PATCH', 'escalation/settings', {'location_enabled': True})
    for index, snapshot in enumerate((None, phone, {**phone, 'latitude': 92},
                                     {**phone, 'captured_at': iso_utc(s.clock() + timedelta(minutes=1))})):
        response = s.manual(f'location-{index:02}', include_location=True, location=snapshot)
        assert response.status_code == 202, response.text
        assert len(response.json()['deliveries']) == 1
        s.clock.step(11)


def test_retry_uncertain_restart_and_atomic_idempotency(scenario):
    s = scenario
    s.pair()
    with ThreadPoolExecutor(max_workers=4) as pool:
        responses = list(pool.map(lambda _: s.manual(), range(4)))
    assert len({response.json()['alert_id'] for response in responses}) == 1
    alert = responses[0].json()
    url = f"alerts/{alert['alert_id']}"
    s.clock.step(8)
    s.bot.failures.append(('sendMessage', TelegramFailure('rate_limited', retry=12)))
    assert s.dispatch()
    assert s.request('GET', url).json()['state'] == 'queued'
    s.clock.step(11)
    assert not s.dispatch()
    s.clock.step()
    s.bot.failures.append(('sendMessage', TelegramFailure('response_unknown', uncertain=True)))
    assert s.dispatch()
    s.clock.step(15)
    assert not s.dispatch()
    assert s.request('GET', url).json()['state'] == 'uncertain'
    second = s.manual('manual-restart').json()
    s.clock.step(8)
    assert s.app.state.telegram.claim(s.device)[2] == 'sendMessage'
    s.clock.step(31)
    assert not s.dispatch()
    logs = s.request('GET', f"alerts/{second['alert_id']}").json()['deliveries'][0]['attempts']
    assert logs[0]['error_code'] == 'worker_interrupted' and logs[0]['outcome'] == 'uncertain'
    upgrade(s.app.state.store.engine)
    assert s.request('GET', url).json()['state'] == 'uncertain'


def test_fixture_requires_explicit_send_and_emits_checkin(scenario):
    s = scenario
    s.pair(device=s.demo)
    assert s.request('POST', 'alerts', {'confirmed': True, 'idempotency_key': 'manual-demo'}, device=s.demo).status_code == 409
    assert s.request('PATCH', 'escalation/settings', {'auto_enabled': True}, device=s.demo).status_code == 200
    for seq in range(3):
        s.sample(s.demo, seq)
        s.clock.step()
    episode = s.active(s.demo)
    assert episode['checkin_state'] == 'pending'
    token = base64.urlsafe_b64encode(b'owner-token').decode().rstrip('=')
    with s.client.websocket_connect(f'/v1/events/live?device_id={s.demo}',
                                    subprotocols=['aura.v1', f'bearer.{token}']) as socket:
        assert socket.accepted_subprotocol == 'aura.v1'
        assert socket.receive_json()['episode']['id'] == episode['id']
    assert s.checkin(s.demo, episode, 'arm_test').status_code == 403
    for seq in range(3, 8):
        s.sample(s.demo, seq)
        s.tick(s.demo)
        s.clock.step()
    dry = s.request('GET', 'alerts', device=s.demo).json()['items']
    assert [(item['reason'], item['state']) for item in dry] == [('auto', 'simulated')]
    assert not s.dispatch(device=s.demo)
    assert not s.bot.calls
    s.sample(s.demo, 8, handler='NORMAL')
    s.clock.step()
    for seq in range(9, 12):
        s.sample(s.demo, seq)
        s.clock.step()
    episode = s.active(s.demo)
    assert s.checkin(s.demo, episode, 'arm_test', test_confirmed=True).status_code == 200
    for seq in range(12, 18):
        s.sample(s.demo, seq)
        s.tick(s.demo)
        s.clock.step()
    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(lambda _: s.tick(s.demo), range(3)))
    assert s.dispatch(device=s.demo) and not s.dispatch(device=s.demo)
    assert s.bot.calls[0][1]['text'].startswith('[TEST / SIMULASI]')
    assert len(s.request('GET', 'alerts', device=s.demo).json()['items']) == 2


@pytest.mark.parametrize('minutes', [1, 11])
def test_configured_minutes_requires_full_continuous_duration(scenario, minutes):
    s = scenario
    s.pair(device=s.demo)
    for invalid in (0, 31, 1.5, True, '2'):
        response = s.request('PATCH', 'escalation/settings', {'panic_duration_minutes': invalid}, device=s.demo)
        assert response.status_code == 422
    settings = s.request('PATCH', 'escalation/settings', {
        'auto_enabled': True, 'panic_duration_minutes': minutes,
    }, device=s.demo).json()
    total = minutes * 60
    assert settings['panic_duration_minutes'] == minutes
    assert settings['alert_after_s'] == total and settings['threshold_s'] == total - 5
    assert s.request('GET', 'escalation/settings').json()['panic_duration_minutes'] is None

    for seconds in range(0, total, 3):
        s.sample(s.demo, seconds)
        s.tick(s.demo)
        if seconds >= total - 5:
            episode = s.active(s.demo)
            assert episode['checkin_state'] == 'pending'
            assert s.checkin(s.demo, episode, 'arm_test', test_confirmed=True).status_code == 200
        s.clock.step(3)
    s.tick(s.demo)  # The deadline alone is insufficient without another qualified reading.
    assert not s.dispatch(device=s.demo)
    s.sample(s.demo, total)
    s.tick(s.demo)
    assert s.dispatch(device=s.demo) and not s.dispatch(device=s.demo)
    assert s.bot.calls[0][1]['text'].startswith('[TEST / SIMULASI]')


def test_duration_change_resets_active_checkin_and_test_consent(scenario):
    s = scenario
    s.pair(device=s.demo)
    s.request('PATCH', 'escalation/settings', {'auto_enabled': True}, device=s.demo)
    for seq in range(3):
        s.sample(s.demo, seq)
        s.clock.step()
    episode = s.active(s.demo)
    assert s.checkin(s.demo, episode, 'arm_test', test_confirmed=True).status_code == 200
    s.request('PATCH', 'escalation/settings', {'panic_duration_minutes': 2}, device=s.demo)
    s.clock.step(5)
    s.sample(s.demo, 3)
    s.tick(s.demo)
    active = s.active(s.demo)
    assert active['checkin_state'] == 'none' and not active['test_armed']
    assert active['qualified_ms'] == 0 and not s.dispatch(device=s.demo)


def test_explicit_demo_test_is_available_for_dispatch_immediately(scenario):
    s = scenario
    contact = s.pair(device=s.demo)
    path = f'trusted-contacts/{contact}/test'
    request = {'idempotency_key': 'quick-test-001'}
    assert s.request('POST', path, {**request, 'confirmed': False}, device=s.demo).status_code == 403
    assert not s.dispatch(device=s.demo)
    assert s.request('POST', path, {**request, 'confirmed': True}, device=s.demo).status_code == 202
    assert s.dispatch(device=s.demo)
    assert s.bot.calls[0][1]['text'].startswith('[TEST / SIMULASI]')


@pytest.mark.parametrize('decision', ['feeling_better', 'canceled'])
def test_checkin_can_stop_escalation(scenario, decision):
    s = scenario
    s.pair(device=s.demo)
    s.request('PATCH', 'escalation/settings', {'auto_enabled': True}, device=s.demo)
    for seq in range(3):
        s.sample(s.demo, seq)
        s.clock.step()
    episode = s.active(s.demo)
    s.checkin(s.demo, episode, 'arm_test', test_confirmed=True)
    s.checkin(s.demo, episode, decision)
    for seq in range(3, 12):
        s.sample(s.demo, seq)
        s.tick(s.demo)
        s.clock.step()
    assert s.active(s.demo)['checkin_state'] == decision
    assert not s.request('GET', 'alerts', device=s.demo).json()['items']
    assert not s.bot.calls


def test_unknown_gap_and_legacy_hardware_remain_safe(scenario):
    s = scenario
    s.pair(device=s.demo)
    s.request('PATCH', 'escalation/settings', {'auto_enabled': True}, device=s.demo)
    for seq in range(3):
        s.sample(s.demo, seq, handler='PENDING_PANIC')
        s.clock.step()
    assert s.active(s.demo) is None
    for seq, extra in enumerate([
        {'bpm': 0}, {'bme_ok': False}, {'prediction_age_ms': 5000},
        {'inferred_at': '2000-01-01T00:00:00Z'}, {'finger_contact': False},
    ]):
        s.sample(s.demo, seq, **extra)
        s.clock.step()
        assert not s.active(s.demo) or s.active(s.demo)['checkin_state'] != 'pending'
    s.sample(s.demo, 6)
    s.clock.step(4)
    s.sample(s.demo, 7)
    s.clock.step()
    s.sample(s.demo, 7)  # Replayed inference with a fresh receive time.
    assert s.active(s.demo)['qualified_ms'] == 0
    assert s.active(s.demo)['checkin_state'] == 'none'
    assert s.request('PATCH', 'escalation/settings', {'auto_enabled': True}).status_code == 409
    for seq in range(12):
        s.sample(s.device, seq, source='hardware', valid=False)
        s.tick(s.device)
        s.clock.step()
    assert s.active(s.device)['state'] == 'suspended'
    assert not s.request('GET', 'alerts').json()['items']
    assert not s.bot.calls


def test_transport_timeout_rate_limit_and_no_token_logs(scenario, monkeypatch, caplog):
    s = scenario
    bot = Telegram('fixture-secret-token')

    async def exchange(request):
        assert request.url.path.startswith('/botfixture-secret-token/')
        if request.url.path.endswith('/sendMessage'):
            return httpx.Response(429, json={'ok': False, 'error_code': 429, 'parameters': {'retry_after': 17}})
        if request.url.path.endswith('/sendLocation'):
            return httpx.Response(403, json={'ok': False, 'error_code': 403})
        raise httpx.ReadTimeout('sensitive URL fixture-secret-token')

    monkeypatch.setattr(bot.client._transport.transport, 'handle_async_request', exchange)
    caplog.set_level(logging.INFO, logger='httpx')
    try:
        for method, code in (('sendMessage', 'rate_limited'), ('sendLocation', 'contact_unreachable'),
                             ('getUpdates', 'response_unknown')):
            with pytest.raises(TelegramFailure) as caught:
                s.client.portal.call(bot.call, method, {})
            assert caught.value.code == code
            assert 'fixture-secret-token' not in str(caught.value)
            if code == 'rate_limited':
                assert caught.value.retry == 17
    finally:
        s.client.portal.call(bot.close)
    assert 'fixture-secret-token' not in caplog.text


@pytest.mark.parametrize('delivery', ['unanswered_disabled', 'presented', 'allow_unanswered', 'broker_lost'])
def test_verified_hardware_requires_fresh_evidence_and_delivery_consent(monkeypatch, delivery):
    device = f'proof-{uuid4().hex}'
    clock, bot = Clock(), Bot()
    settings = Settings(
        database_url=os.getenv('AURA_TEST_DATABASE_URL', 'sqlite:///:memory:'),
        tokens={device: 'owner-token'}, mqtt_host='broker.invalid', mqtt_username='fixture',
        mqtt_password='fixture', topics={'private/aura': Topic(device, model_status='real',
                                                               quality_contract='inference-v1')},
        escalation=EscalationConfig(update_mode='webhook', webhook_secret='x' * 32,
                                    auto_enabled=True, threshold_s=2, checkin_s=5),
    )
    monkeypatch.setattr(Collector, 'start_mqtt', lambda collector: collector.set_broker(True))
    app = create_app(settings, transport=bot, now=clock, run_workers=False)
    with TestClient(app) as client:
        s = Scenario(client, app, bot, clock, device, None, None)
        contact = s.pair()
        assert s.request('PATCH', 'escalation/settings', {
            'auto_enabled': True, 'allow_unanswered': delivery == 'allow_unanswered',
        }).status_code == 200
        for seq in range(3):
            s.sample(device, seq, source='hardware')
            s.clock.step()
        episode = s.active(device)
        assert episode['checkin_state'] == 'pending'
        if delivery in ('presented', 'broker_lost'):
            assert s.checkin(device, episode, 'presented').status_code == 200
        for seq in range(3, 8):
            s.sample(device, seq, source='hardware')
            s.tick(device)
            s.clock.step()
        if delivery == 'broker_lost':
            s.client.portal.call(app.state.collector.set_broker, False)
        if delivery in ('presented', 'allow_unanswered'):
            assert s.dispatch()
            assert s.bot.calls[-1][1]['text'].startswith('AURA-Sense — Permintaan pendampingan')
            assert s.request('GET', 'alerts').json()['items'][0]['state'] == 'api_accepted'
        else:
            assert not s.dispatch() and not s.bot.calls
            if delivery == 'broker_lost':
                assert s.request('GET', 'alerts').json()['items'][0]['state'] == 'canceled'
        s.clock.step(10)
        result = s.checkin(device, episode, 'help_requested', contact_ids=[contact], alert={
            'device_id': device, 'confirmed': True, 'idempotency_key': 'checkin-manual',
        })
        assert result.status_code == 202, result.text
        assert result.json()['reason'] == 'manual'


def test_mqtt_retained_duplicate_and_legacy_fields_are_compatible(monkeypatch, scenario):
    import json
    from types import SimpleNamespace

    s = scenario
    collector = s.app.state.collector
    entry = next(iter(collector.settings.topics))
    fake = SimpleNamespace(tls_set=lambda: None, connect_async=lambda *args, **kwargs: None,
                           reconnect_delay_set=lambda **kwargs: None, loop_start=lambda: None)
    monkeypatch.setattr('backend.collector.mqtt.Client', lambda *_: fake)
    captured = []
    received = Event()

    def enqueue(row, stamp, proof):
        if row['device_id'] == s.device:
            captured.append((row, stamp, proof))
            received.set()

    monkeypatch.setattr(collector, 'enqueue', enqueue)
    try:
        s.client.portal.call(collector.start_mqtt)
        payload = dict(wristband_worn=True, bpm=73, spo2=98, room_temp=28.5, breath_hum=60,
                       handler_status='CONFIRMED_PANIC', ai_prediction='Acute_Panic')
        for retained, duplicate in [(True, False), (False, True), (False, False)]:
            envelope = SimpleNamespace(topic=entry, retain=retained, dup=duplicate,
                                       payload=json.dumps(payload).encode())
            s.client.portal.call(fake.on_message, fake, None, envelope)
        assert received.wait(2)
        assert len(captured) == 1
        row, _, proof = captured[0]
        assert row['device_id'] == s.device and row['finger_contact'] and row['bme_temp'] == 28.5
        assert proof is None
    finally:
        collector.mqtt = None


def test_migration_preserves_existing_session_and_outbox_survives_restart(tmp_path):
    clock, bot = Clock(), Bot()
    device = f'upgrade-{uuid4().hex}'
    database = os.getenv('AURA_TEST_DATABASE_URL', f'sqlite:///{tmp_path.joinpath("existing.sqlite3").as_posix()}')
    settings = Settings(database_url=database, tokens={device: 'owner-token'},
                        topics={'private/aura': Topic(device)},
                        escalation=EscalationConfig(update_mode='webhook', webhook_secret='x' * 32))
    legacy = Store(database, settings.tokens)
    try:
        session = legacy.start(device, 'hardware')
    finally:
        legacy.close()

    app = create_app(settings, transport=bot, now=clock, run_workers=False)
    with TestClient(app) as client:
        s = Scenario(client, app, bot, clock, device, None, None)
        assert s.request('GET', f"sessions/{session['session_id']}").status_code == 200
        s.pair()
        receipt = s.manual().json()
        assert receipt['state'] == 'queued'

    restarted = create_app(settings, transport=bot, now=clock, run_workers=False)
    with TestClient(restarted) as client:
        s = Scenario(client, restarted, bot, clock, device, None, None)
        assert s.manual().json()['alert_id'] == receipt['alert_id']
        clock.step(8)
        assert s.dispatch() and not s.dispatch()
        assert s.request('GET', f"alerts/{receipt['alert_id']}").json()['state'] == 'api_accepted'
        assert s.request('GET', f"sessions/{session['session_id']}").json()['ended_at'] is None


def test_polling_pairs_private_chat_and_advances_offset():
    class PollingBot(Bot):
        def __init__(self):
            super().__init__()
            self.incoming = asyncio.Queue()
            self.prompt = Event()
            self.consent = Event()
            self.offset = None

        async def call(self, method, body):
            if method == 'getUpdates':
                self.offset = body.get('offset')
                return [await self.incoming.get()]
            result = await super().call(method, body)
            if method == 'sendMessage':
                self.prompt.set()
            if method == 'answerCallbackQuery':
                self.consent.set()
            return result

    clock, bot = Clock(), PollingBot()
    device = f'poll-{uuid4().hex}'
    uid = (uuid4().int % 10**12) * 1000
    settings = Settings(
        database_url=os.getenv('AURA_TEST_DATABASE_URL', 'sqlite:///:memory:'),
        tokens={device: 'owner-token'},
    )
    app = create_app(settings, transport=bot, now=clock)
    with TestClient(app) as client:
        s = Scenario(client, app, bot, clock, device, None, None)
        invitation = s.invite()
        token = parse_qs(urlparse(invitation['url']).query)['start'][0]
        chat, sender = {'type': 'private', 'id': 123}, {'id': 123, 'is_bot': False}
        client.portal.call(bot.incoming.put, {
            'update_id': uid, 'message': {'chat': chat, 'from': sender, 'text': f'/start {token}'},
        })
        assert bot.prompt.wait(3)
        button = bot.calls[-1][1]['reply_markup']['inline_keyboard'][0][0]['callback_data']
        client.portal.call(bot.incoming.put, {
            'update_id': uid + 1, 'callback_query': {'id': 'poll-consent', 'data': button,
                                                     'message': {'chat': chat}, 'from': sender},
        })
        assert bot.consent.wait(3)
        assert bot.offset in (uid + 1, uid + 2)
        assert s.request('GET', 'trusted-contacts').json()['items'][0]['status'] == 'verified'
        assert client.post('/v1/webhooks/telegram', json={'update_id': uid + 2}).status_code == 404
