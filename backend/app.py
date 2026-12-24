import asyncio
import base64
import binascii
import hmac
from contextlib import asynccontextmanager
from typing import Annotated, Literal

import anyio
import httpx
from fastapi import FastAPI, Header, HTTPException, Path, Query, Response, WebSocket, WebSocketDisconnect
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field, model_validator

from .assistant import gemini_answer
from .alerts import Alerts
from .collector import Collector
from .config import Settings
from .episodes import Episodes
from .escalation_api import mount_escalation
from .migrate import upgrade
from .store import Conflict, NotFound, Store
from .telegram import Telegram, TelegramWorker
from .telemetry import ID_PATTERN, utc_now, valid_id
from .trusted_contacts import ContactBook


DeviceQuery = Annotated[str, Query(pattern=ID_PATTERN)]
SessionPath = Annotated[str, Path(pattern=ID_PATTERN)]
Authorization = Annotated[str | None, Header()]


class DeviceRequest(BaseModel):
    device_id: str = Field(pattern=ID_PATTERN)


class StartRequest(DeviceRequest):
    source: Literal['hardware', 'simulation']


class StopRequest(DeviceRequest):
    status: Literal['ended']


class AssistantRequest(DeviceRequest):
    context: Literal['session', 'live'] = 'session'
    session_id: str | None = Field(default=None, pattern=ID_PATTERN)
    intent: Literal['summary', 'grounding', 'question']
    question: str | None = Field(default=None, max_length=500)
    consent: bool = Field(strict=True)

    @model_validator(mode='after')
    def valid_context(self):
        if (self.context == 'session') != (self.session_id is not None):
            raise ValueError('Session context requires a session ID; live context does not')
        if self.intent == 'question':
            if self.question is None or not self.question.strip():
                raise ValueError('Question required')
            self.question = self.question.strip()
        elif self.question is not None:
            raise ValueError('Question is only allowed with question intent')
        return self


def create_app(settings=None, *, transport=None, now=utc_now, run_workers=True):
    settings = settings or Settings.from_env()

    @asynccontextmanager
    async def lifespan(app):
        store = Store(settings.database_url, settings.tokens)
        collector = Collector(settings, store, now=now)
        app.state.store = store
        app.state.collector = collector
        bot = None
        tasks = []
        try:
            upgrade(store.engine)
            bot = transport or (Telegram(settings.escalation.token, settings.escalation.username)
                                if settings.escalation.token else None)
            alerts = app.state.alerts = Alerts(store, settings, bot is not None, now)
            contacts = app.state.contacts = ContactBook(store, settings, now)
            episodes = app.state.episodes = Episodes(
                store, alerts, collector.broker_status, lambda: collector.broker_connected_since, now)
            collector.episodes = episodes
            worker = app.state.telegram = TelegramWorker(store, settings, alerts, episodes, contacts, bot, now)
            collector.start()
            if run_workers:
                tasks.append(asyncio.create_task(worker.run_engine()))
                if bot:
                    tasks.append(asyncio.create_task(worker.run_dispatch()))
                    if settings.escalation.update_mode == 'polling':
                        tasks.append(asyncio.create_task(worker.poll()))
            yield
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
            await collector.close()
            if bot and transport is None:
                await bot.close()
            store.close()

    app = FastAPI(title='AURA-Sense API', version='1.0.0', lifespan=lifespan)
    app.add_middleware(
        CORSMiddleware, allow_origins=list(settings.origins),
        allow_methods=['GET', 'POST', 'PATCH', 'DELETE'], allow_headers=['Authorization', 'Content-Type'],
    )

    def authorize(device, authorization):
        if not authorization or not authorization.startswith('Bearer '):
            raise HTTPException(401, 'Bearer token required', headers={'WWW-Authenticate': 'Bearer'})
        expected = settings.tokens.get(device)
        supplied = authorization[7:]
        if expected is None or not hmac.compare_digest(supplied.encode(), expected.encode()):
            raise HTTPException(403, 'Device access denied')

    @app.exception_handler(NotFound)
    async def missing(request, error):
        return JSONResponse(status_code=404, content={'detail': str(error)})

    @app.exception_handler(Conflict)
    async def conflict(request, error):
        return JSONResponse(status_code=409, content={'detail': str(error)})

    @app.exception_handler(RequestValidationError)
    async def validation(request, error):
        if request.url.path.startswith(('/v1/trusted-contacts', '/v1/escalation', '/v1/episodes', '/v1/alerts')):
            return JSONResponse(status_code=422, content={'detail': 'Input tidak valid. Periksa kembali isian.'})
        return await request_validation_exception_handler(request, error)

    @app.get('/health')
    def health():
        return {'status': 'ok'}

    @app.get('/v1/telemetry/latest')
    def latest(device_id: DeviceQuery, authorization: Authorization = None):
        authorize(device_id, authorization)
        row = app.state.store.latest(device_id)
        if row is None:
            return Response(status_code=204)
        return {**row, 'broker_connected': app.state.collector.broker_status(device_id)}

    def websocket_device(socket):
        device = socket.query_params.get('device_id')
        origin = socket.headers.get('origin')
        authorization = socket.headers.get('authorization')
        protocols = socket.scope.get('subprotocols', [])
        selected = None
        # Browsers cannot set an Authorization header on WebSocket handshakes.
        # Authenticate through offered subprotocols and echo only the fixed protocol.
        if 'aura.v1' in protocols and not authorization:
            encoded = next((p[7:] for p in protocols if p.startswith('bearer.')), '')
            try:
                token = base64.b64decode(encoded + '=' * (-len(encoded) % 4), altchars=b'-_', validate=True).decode('utf-8')
                authorization = f'Bearer {token}'
                selected = 'aura.v1'
            except (ValueError, binascii.Error):
                pass
        if not valid_id(device) or (origin is not None and origin not in settings.origins):
            raise HTTPException(403)
        authorize(device, authorization)
        return device, selected

    @app.websocket('/v1/telemetry/live')
    async def live(socket: WebSocket):
        try:
            device, selected = websocket_device(socket)
        except HTTPException:
            await socket.close(code=1008)
            return

        collector = app.state.collector
        queue = collector.subscribe(device)
        try:
            await socket.accept(subprotocol=selected)
            await socket.send_json(collector.connection(device))
            row = await asyncio.to_thread(app.state.store.latest, device)
            if row is not None:
                await socket.send_json({**row, 'broker_connected': collector.broker_status(device)})

            message = None
            async with anyio.create_task_group() as group:
                async def send():
                    try:
                        while True:
                            await socket.send_json(await queue.get())
                    except WebSocketDisconnect:
                        pass
                    finally:
                        group.cancel_scope.cancel()

                group.start_soon(send)
                message = await socket.receive()
                group.cancel_scope.cancel()
            # The telemetry stream is read-only.
            if message is not None and message['type'] != 'websocket.disconnect':
                await socket.close(code=1008)
        except WebSocketDisconnect:
            pass
        finally:
            collector.unsubscribe(device, queue)

    @app.get('/v1/sessions')
    def history(device_id: DeviceQuery, authorization: Authorization = None):
        authorize(device_id, authorization)
        return {'items': app.state.store.history(device_id)}

    @app.post('/v1/sessions', status_code=201)
    def start(body: StartRequest, authorization: Authorization = None):
        authorize(body.device_id, authorization)
        return app.state.store.start(body.device_id, body.source)

    @app.get('/v1/sessions/{session_id}')
    def detail(session_id: SessionPath, device_id: DeviceQuery, authorization: Authorization = None):
        authorize(device_id, authorization)
        return app.state.store.detail(device_id, session_id)

    @app.patch('/v1/sessions/{session_id}', status_code=204)
    def stop(session_id: SessionPath, body: StopRequest, authorization: Authorization = None):
        authorize(body.device_id, authorization)
        app.state.store.stop(body.device_id, session_id)
        return Response(status_code=204)

    @app.delete('/v1/sessions/{session_id}', status_code=204)
    def remove(session_id: SessionPath, device_id: DeviceQuery, authorization: Authorization = None):
        authorize(device_id, authorization)
        app.state.store.remove(device_id, session_id)
        return Response(status_code=204)

    @app.post('/v1/assistant')
    async def assistant(body: AssistantRequest, authorization: Authorization = None):
        authorize(body.device_id, authorization)
        if not body.consent:
            raise HTTPException(403, 'Consent required for this request')
        if body.context == 'live':
            if app.state.collector.broker_status(body.device_id) is False:
                raise HTTPException(409, 'Live broker disconnected')
            session = await asyncio.to_thread(app.state.store.live_context, body.device_id)
        else:
            session = await asyncio.to_thread(app.state.store.detail, body.device_id, body.session_id)
            if session['ended_at'] is None or not session['readings']:
                raise HTTPException(409, 'Assistant requires a completed session with readings')
        if not settings.gemini_key:
            raise HTTPException(503, 'Assistant is not configured')
        try:
            return {'answer': await gemini_answer(settings, session, body.intent,
                                                  context=body.context, question=body.question)}
        except (httpx.HTTPError, ValueError, KeyError, IndexError, TypeError):
            raise HTTPException(502, 'Assistant temporarily unavailable')

    mount_escalation(app, settings, authorize, websocket_device)
    return app
