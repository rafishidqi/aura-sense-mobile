import asyncio
import hmac
import json
from hashlib import sha256
from typing import Annotated, Literal

import anyio
from fastapi import Header, HTTPException, Path, Query, Request, Response, WebSocket, WebSocketDisconnect
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, StrictBool, StringConstraints, ValidationError, field_validator

from .alerts import episode_for
from .telemetry import ID_PATTERN


DeviceQuery = Annotated[str, Query(pattern=ID_PATTERN)]
Authorization = Annotated[str | None, Header()]
Resource = Annotated[str, Path(pattern=r'^[a-f0-9-]{36}$')]
ResourceId = Annotated[str, StringConstraints(pattern=r'^[a-f0-9-]{36}$')]
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=60,
                                       pattern=r'^[^\x00-\x1f\x7f]+$')]
Phone = Annotated[str, StringConstraints(pattern=r'^\+?[0-9]{5,18}$')]


class Scoped(BaseModel):
    model_config = ConfigDict(extra='forbid')
    device_id: str = Field(pattern=ID_PATTERN)


class Invitation(Scoped):
    display_name: Name
    inviter_name: Name
    phone: Phone | None = None


class ContactEdit(Scoped):
    display_name: Name = ''
    phone: Phone | None = None
    is_primary: Literal[True] = True


class PreferenceEdit(Scoped):
    auto_enabled: StrictBool = False
    location_enabled: StrictBool = False
    allow_unanswered: StrictBool = False
    include_secondary: StrictBool = False
    panic_duration_minutes: int | None = Field(default=None, strict=True, ge=1, le=30)


class Location(BaseModel):
    model_config = ConfigDict(extra='forbid', allow_inf_nan=False, strict=True)
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    accuracy_m: float = Field(ge=0, le=100000)
    captured_at: Annotated[AwareDatetime, Field(strict=False)]
    source: Literal['phone'] = 'phone'


class AlertInput(Scoped):
    confirmed: StrictBool
    idempotency_key: str = Field(pattern=r'^[A-Za-z0-9_-]{8,64}$')
    include_location: StrictBool = False
    location: Location | None = None

    @field_validator('location', mode='before')
    @classmethod
    def optional_snapshot(cls, value):
        if value is not None:
            try:
                return Location.model_validate(value)
            except ValidationError:
                pass
        return None

    def params(self, episode_id=None, ids=None):
        if not self.confirmed:
            raise HTTPException(403, 'Konfirmasi pengiriman diperlukan.')
        fingerprint = json.dumps([episode_id, sorted(ids or []), self.include_location], separators=(',', ':'))
        # The receipt key binds the action, recipients and choice to share, without retaining a location hash.
        return dict(key=self.idempotency_key, confirmed=True, ids=ids, include_location=self.include_location,
                    location=self.location.model_dump(exclude={'source'}) if self.include_location and self.location else None,
                    fingerprint=sha256(fingerprint.encode()).hexdigest())


class Manual(AlertInput):
    episode_id: ResourceId | None = None
    contact_ids: list[ResourceId] | None = Field(default=None, min_length=1, max_length=3)


class CheckIn(Scoped):
    decision: Literal['presented', 'feeling_better', 'canceled', 'help_requested', 'arm_test']
    alert: AlertInput | None = None
    contact_ids: list[ResourceId] | None = Field(default=None, min_length=1, max_length=3)
    test_confirmed: StrictBool = False


def mount_escalation(app, settings, authorize, websocket_device):
    def services(authorization, device):
        authorize(device, authorization)
        return app.state.alerts, app.state.contacts, app.state.episodes

    def bot_required(alerts):
        if not alerts.available:
            raise HTTPException(503, 'Telegram belum dikonfigurasi di server.')

    @app.get('/v1/trusted-contacts')
    def contacts(device_id: DeviceQuery, authorization: Authorization = None):
        _, book, _ = services(authorization, device_id)
        return {'items': book.list(device_id)}

    @app.post('/v1/trusted-contacts/invitations', status_code=201)
    def invite(body: Invitation, authorization: Authorization = None):
        alerts, book, _ = services(authorization, body.device_id)
        bot_required(alerts)
        return book.invite(body.device_id, body.model_dump(exclude={'device_id'}))

    @app.post('/v1/trusted-contacts/{contact_id}/invitation', status_code=201)
    def reinvite(contact_id: Resource, body: Scoped, authorization: Authorization = None):
        alerts, book, _ = services(authorization, body.device_id)
        bot_required(alerts)
        return book.invite(body.device_id, contact_id=contact_id)

    @app.patch('/v1/trusted-contacts/{contact_id}')
    def edit(contact_id: Resource, body: ContactEdit, authorization: Authorization = None):
        _, book, _ = services(authorization, body.device_id)
        return book.edit(body.device_id, contact_id, body.model_dump(exclude={'device_id'}, exclude_unset=True))

    @app.delete('/v1/trusted-contacts/{contact_id}', status_code=204)
    def remove(contact_id: Resource, device_id: DeviceQuery, authorization: Authorization = None):
        _, book, _ = services(authorization, device_id)
        book.remove(device_id, contact_id)
        return Response(status_code=204)

    @app.get('/v1/escalation/settings')
    def get_settings(device_id: DeviceQuery, authorization: Authorization = None):
        alerts, _, _ = services(authorization, device_id)
        return alerts.read_preferences(device_id)

    @app.patch('/v1/escalation/settings')
    def change_settings(body: PreferenceEdit, authorization: Authorization = None):
        alerts, _, _ = services(authorization, body.device_id)
        return alerts.edit_preferences(body.device_id, body.model_dump(exclude={'device_id'}, exclude_unset=True))

    @app.get('/v1/episodes/active')
    def active(device_id: DeviceQuery, authorization: Authorization = None):
        _, _, tracker = services(authorization, device_id)
        return {'episode': tracker.get_active(device_id)}

    @app.post('/v1/episodes/{episode_id}/check-in')
    def checkin(episode_id: Resource, body: CheckIn, response: Response, authorization: Authorization = None):
        alerts, _, tracker = services(authorization, body.device_id)
        request = None
        if body.decision == 'help_requested':
            bot_required(alerts)
            if body.alert is None or body.alert.device_id != body.device_id:
                raise HTTPException(422, 'Permintaan bantuan untuk perangkat ini diperlukan.')
            request = body.alert.params(episode_id=episode_id, ids=body.contact_ids)
            response.status_code = 202
        if body.decision == 'arm_test' and not body.test_confirmed:
            raise HTTPException(403, 'Konfirmasi TEST diperlukan.')
        return tracker.checkin(body.device_id, episode_id, body.decision, request)

    @app.post('/v1/alerts', status_code=202)
    def request_help(body: Manual, authorization: Authorization = None):
        service, _, _ = services(authorization, body.device_id)
        bot_required(service)
        params = body.params(episode_id=body.episode_id, ids=body.contact_ids)
        with service.store.transaction(body.device_id) as db:
            episode = episode_for(db, body.device_id, body.episode_id) if body.episode_id else None
            result = service.request(db, body.device_id, reason='manual', episode=episode, **params)
        return result

    @app.post('/v1/trusted-contacts/{contact_id}/test', status_code=202)
    def test_contact(contact_id: Resource, body: AlertInput, authorization: Authorization = None):
        service, _, _ = services(authorization, body.device_id)
        bot_required(service)
        with service.store.transaction(body.device_id) as db:
            return service.request(db, body.device_id, reason='test', **body.params(ids=[contact_id]))

    @app.get('/v1/alerts')
    def history(device_id: DeviceQuery, authorization: Authorization = None,
                limit: Annotated[int, Query(ge=1, le=50)] = 20,
                offset: Annotated[int, Query(ge=0, le=100000)] = 0):
        service, _, _ = services(authorization, device_id)
        return service.history(device_id, limit, offset)

    @app.get('/v1/alerts/{alert_id}')
    def detail(alert_id: Resource, device_id: DeviceQuery, authorization: Authorization = None):
        service, _, _ = services(authorization, device_id)
        return service.detail(device_id, alert_id)

    @app.post('/v1/alerts/{alert_id}/cancel')
    def cancel(alert_id: Resource, body: Scoped, authorization: Authorization = None):
        service, _, _ = services(authorization, body.device_id)
        return service.cancel(body.device_id, alert_id)

    @app.websocket('/v1/events/live')
    async def events(socket: WebSocket):
        try:
            device, protocol = websocket_device(socket)
        except HTTPException:
            await socket.close(code=1008)
            return
        try:
            await socket.accept(subprotocol=protocol)
            async with anyio.create_task_group() as group:
                async def send():
                    previous = object()
                    try:
                        while True:
                            state = await asyncio.to_thread(app.state.episodes.get_active, device)
                            current = {k: v for k, v in state.items() if k not in ('server_time', 'qualified_ms')} if state else None
                            if current != previous:
                                await socket.send_json({'type': 'episode', 'episode': state})
                                previous = current
                            await asyncio.sleep(1)
                    except WebSocketDisconnect:
                        pass
                    finally:
                        group.cancel_scope.cancel()

                group.start_soon(send)
                message = await socket.receive()
                group.cancel_scope.cancel()
            if message['type'] != 'websocket.disconnect':
                await socket.close(code=1008)
        except WebSocketDisconnect:
            pass

    @app.post('/v1/webhooks/telegram', status_code=204)
    async def webhook(request: Request):
        config = settings.escalation
        if config.update_mode != 'webhook' or not app.state.alerts.available:
            raise HTTPException(404)
        secret = request.headers.get('x-telegram-bot-api-secret-token', '')
        if not hmac.compare_digest(secret.encode(), config.webhook_secret.encode()):
            raise HTTPException(403)
        body = bytearray()
        async for chunk in request.stream():
            body.extend(chunk)
            if len(body) > 65536:
                raise HTTPException(413)
        try:
            update = json.loads(body)
            if not isinstance(update, dict) or type(update.get('update_id')) is not int:
                raise ValueError
        except (ValueError, UnicodeError, RecursionError):
            raise HTTPException(400, 'Invalid Telegram update') from None
        await app.state.telegram.handle_update(update)
        return Response(status_code=204)
