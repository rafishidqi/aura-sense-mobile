import base64
import os
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from backend.app import create_app
from backend.assistant import summarize
from backend.config import Settings
from backend.telemetry import normalize, utc_now


@pytest.fixture
def api():
    device = f'test-{uuid4().hex}'
    other = f'other-{uuid4().hex}'
    database = os.getenv('AURA_TEST_DATABASE_URL', 'sqlite:///:memory:')
    settings = Settings(database_url=database, tokens={device: 'test-token', other: 'other-token'})
    app = create_app(settings)
    with TestClient(app, headers={'Authorization': 'Bearer test-token'}) as client:
        yield client, app, device, other


def record(client, app, device, source='hardware', **overrides):
    received_at = utc_now()
    raw = {'bpm': 76, 'spo2': 98, 'breath_hum': 64.5, 'finger_contact': True,
           'handler_status': 'NORMAL', 'ai_prediction': 'Normal_Active', **overrides}
    row = normalize(raw, device, source, 'demo', received_at)
    client.portal.call(app.state.collector.record, row, received_at)
    return row


def test_sessions_and_live_scope(api):
    client, app, device, other = api
    query = {'device_id': device}
    assert client.get('/v1/telemetry/latest', params=query).status_code == 204
    assert client.get('/v1/sessions', params={'device_id': other}).status_code == 403
    preflight = client.options('/v1/telemetry/latest', headers={
        'Origin': 'http://localhost:8080', 'Access-Control-Request-Method': 'GET',
        'Access-Control-Request-Headers': 'authorization',
    })
    assert preflight.status_code == 200
    assert preflight.headers['access-control-allow-origin'] == 'http://localhost:8080'
    token = base64.urlsafe_b64encode(b'test-token').decode().rstrip('=')
    with client.websocket_connect(f'/v1/telemetry/live?device_id={device}',
                                  headers={'Authorization': '', 'Origin': 'http://localhost:8080'},
                                  subprotocols=['aura.v1', f'bearer.{token}']) as socket:
        assert socket.accepted_subprotocol == 'aura.v1'
        assert socket.receive_json()['type'] == 'connection'
        first = record(client, app, device)
        assert socket.receive_json()['received_at'] == first['received_at']
        assert client.get('/v1/telemetry/latest', params=query).json()['bpm'] == 76
        start = client.post('/v1/sessions', json={**query, 'source': 'hardware'})
        assert start.status_code == 201
        session_id = start.json()['session_id']
        url = f'/v1/sessions/{session_id}'
        assert client.post('/v1/sessions', json={**query, 'source': 'simulation'}).status_code == 409
        assert client.delete(url, params=query).status_code == 409
        record(client, app, device, bpm=80)
        record(client, app, device, source='simulation')
        record(client, app, other)
        assert socket.receive_json()['bpm'] == 80
        assert socket.receive_json()['data_source'] == 'simulation'
        assert client.patch(url, json={**query, 'status': 'ended'}).status_code == 204
        assert client.patch(url, json={**query, 'status': 'ended'}).status_code == 204
        record(client, app, device, bpm=90)
        detail = client.get(url, params=query).json()
        assert detail['reading_count'] == 1
        assert detail['readings'][0]['bpm'] == 80
        assert detail['ended_at'] is not None
        assert summarize(detail)['mean_bpm'] == 80
        assert client.get('/v1/sessions', params=query).json()['items'][0]['session_id'] == session_id
        assert client.get(url, params={'device_id': other}, headers={'Authorization': 'Bearer other-token'}).status_code == 404
        request = {**query, 'session_id': session_id, 'intent': 'summary', 'consent': False}
        assert client.post('/v1/assistant', json=request).status_code == 403
        assert client.post('/v1/assistant', json={**request, 'consent': True}).status_code == 503
        assert client.delete(url, params=query).status_code == 204
        assert client.get(url, params=query).status_code == 404


def test_websocket_denial(api):
    client, _, device, other = api
    with pytest.raises(WebSocketDisconnect):
        with client.websocket_connect(f'/v1/telemetry/live?device_id={other}'):
            pass
    with pytest.raises(WebSocketDisconnect):
        with client.websocket_connect(f'/v1/telemetry/live?device_id={device}', headers={'Origin': 'https://other.example'}):
            pass
    with client.websocket_connect(f'/v1/telemetry/live?device_id={device}') as socket:
        assert socket.receive_json()['type'] == 'connection'


def test_payload_validation():
    raw = {'bpm': 0, 'spo2': 0, 'breath_hum': 65, 'wristband_worn': False,
           'room_temp': 30, 'handler_status': 'NO_CONTACT', 'ai_confidence': 2}
    row = normalize(raw, 'aura-001', 'hardware', 'demo', utc_now())
    assert row['finger_contact'] is False and row['bme_temp'] == 30
    assert row['ai_confidence'] is None
    for invalid in ({'bpm': True}, {'spo2': 101}, {'breath_hum': float('nan')},
                    {'device_id': 'other'}, {'retain': True}, {'finger_contact': True}):
        with pytest.raises(ValueError):
            normalize({**raw, **invalid}, 'aura-001', 'hardware', 'demo', utc_now())


def test_assistant_live_and_session_question(monkeypatch):
    calls = []
    async def fake_gemini(settings, session, intent, *, context, question):
        calls.append((context, intent, question, summarize(session)))
        return 'Ringkasan sintetis.'
    monkeypatch.setattr('backend.app.gemini_answer', fake_gemini)
    settings = Settings(database_url='sqlite:///:memory:', tokens={'aura-test': 'local'}, gemini_key='fake-key')
    app = create_app(settings)
    with TestClient(app, headers={'Authorization': 'Bearer local'}) as client:
        body = {'device_id': 'aura-test', 'context': 'live', 'intent': 'question', 'question': 'Bagaimana ringkasan?', 'consent': True}
        assert client.post('/v1/assistant', json=body).status_code == 409
        assert client.post('/v1/assistant', json={**body, 'consent': False}).status_code == 403
        record(client, app, 'aura-test', source='simulation')
        assert client.post('/v1/assistant', json=body).json()['answer'] == 'Ringkasan sintetis.'
        assert calls[0][:3] == ('live', 'question', 'Bagaimana ringkasan?')
        assert calls[0][3]['source'] == 'simulation'
        assert 'device_id' not in calls[0][3] and 'readings' not in calls[0][3]
        start = client.post('/v1/sessions', json={'device_id': 'aura-test', 'source': 'simulation'}).json()
        record(client, app, 'aura-test', source='simulation')
        client.patch(f"/v1/sessions/{start['session_id']}", json={'device_id': 'aura-test', 'status': 'ended'})
        assert client.post('/v1/assistant', json={**body, 'context': 'session', 'session_id': start['session_id']}).status_code == 200
        assert calls[1][0] == 'session'
