from contextlib import contextmanager
from datetime import datetime, timedelta
from threading import RLock
from uuid import uuid4

from sqlalchemy import (
    JSON, Column, DateTime, ForeignKey, Index, Integer, MetaData, String, Table,
    create_engine, delete, event, func, insert, select, update,
)
from sqlalchemy.pool import StaticPool

from .telemetry import iso_utc, utc_now


metadata = MetaData()
devices = Table('aura_devices', metadata, Column('id', String(96), primary_key=True))
sessions = Table(
    'aura_sessions', metadata,
    Column('id', String(96), primary_key=True),
    Column('device_id', ForeignKey(devices.c.id), nullable=False, index=True),
    Column('source', String(16), nullable=False),
    Column('model_status', String(8), nullable=False),
    Column('started_at', DateTime(timezone=True), nullable=False),
    Column('ended_at', DateTime(timezone=True)),
)
Index('aura_one_active_session', sessions.c.device_id, unique=True,
      postgresql_where=sessions.c.ended_at.is_(None), sqlite_where=sessions.c.ended_at.is_(None))
readings = Table(
    'aura_readings', metadata,
    Column('id', Integer, primary_key=True),
    Column('device_id', ForeignKey(devices.c.id), nullable=False),
    Column('session_id', ForeignKey(sessions.c.id, ondelete='CASCADE'), index=True),
    Column('received_at', DateTime(timezone=True), nullable=False),
    Column('payload', JSON, nullable=False),
)
Index('aura_latest_reading', readings.c.device_id, readings.c.received_at, readings.c.id)


class NotFound(Exception):
    pass


class Conflict(Exception):
    pass


class Store:
    def __init__(self, database_url, device_ids):
        options = {'pool_pre_ping': True, 'hide_parameters': True}
        if database_url.startswith('sqlite'):
            options['connect_args'] = {'check_same_thread': False}
            if database_url.endswith(':memory:'):
                options['poolclass'] = StaticPool
        self.engine = create_engine(database_url, **options)
        self.lock = RLock()
        if self.engine.dialect.name == 'sqlite':
            @event.listens_for(self.engine, 'connect')
            def enable_foreign_keys(connection, _):
                connection.execute('PRAGMA foreign_keys=ON')
        metadata.create_all(self.engine)
        with self.engine.begin() as db:
            for device in device_ids:
                if db.scalar(select(devices.c.id).where(devices.c.id == device)) is None:
                    db.execute(insert(devices).values(id=device))

    @contextmanager
    def transaction(self, device):
        # Lock the device for session transitions and collector writes.
        with self.lock, self.engine.begin() as db:
            db.execute(select(devices.c.id).where(devices.c.id == device).with_for_update()).one()
            yield db

    def _active(self, db, device):
        return db.execute(select(sessions).where(
            sessions.c.device_id == device, sessions.c.ended_at.is_(None)
        )).mappings().one_or_none()

    def _session(self, db, device, session_id):
        item = db.execute(select(sessions).where(
            sessions.c.device_id == device, sessions.c.id == session_id
        )).mappings().one_or_none()
        if item is None:
            raise NotFound('Session not found')
        return item

    def _latest(self, db, device):
        return db.scalar(select(readings.c.payload).where(readings.c.device_id == device)
                         .order_by(readings.c.received_at.desc(), readings.c.id.desc()).limit(1))

    def _serialize(self, db, item, detail=False):
        result = {
            'session_id': item['id'], 'device_id': item['device_id'],
            'source': item['source'], 'model_status': item['model_status'],
            'started_at': iso_utc(item['started_at']),
            'ended_at': iso_utc(item['ended_at']) if item['ended_at'] else None,
        }
        if detail:
            result['readings'] = list(db.scalars(select(readings.c.payload).where(
                readings.c.session_id == item['id']
            ).order_by(readings.c.received_at, readings.c.id)))
            result['reading_count'] = len(result['readings'])
        else:
            result['reading_count'] = db.scalar(select(func.count()).select_from(readings).where(
                readings.c.session_id == item['id']
            ))
        return result

    def ingest(self, row, received_at, observe=None, proof=None):
        device = row['device_id']
        with self.transaction(device) as db:
            # Include a delayed collector write only if its reception time falls in the session.
            item = db.execute(select(sessions).where(
                sessions.c.device_id == device, sessions.c.source == row['data_source'],
                sessions.c.started_at <= received_at,
                (sessions.c.ended_at.is_(None) | (sessions.c.ended_at > received_at)),
            ).order_by(sessions.c.started_at.desc()).limit(1)).mappings().one_or_none()
            session_id = item['id'] if item else None
            db.execute(insert(readings).values(device_id=device, session_id=session_id,
                                              received_at=received_at, payload=row))
            if item and item['model_status'] == 'real' and row['model_status'] != 'real':
                db.execute(update(sessions).where(sessions.c.id == session_id).values(model_status='demo'))
            if observe:
                # A delivery claim must observe the same episode state as the committed telemetry.
                observe(db, row, received_at, proof, session_id)

    def latest(self, device):
        with self.transaction(device) as db:
            return self._latest(db, device)

    def live_context(self, device):
        now = utc_now()
        with self.transaction(device) as db:
            rows = list(db.scalars(select(readings.c.payload).where(
                readings.c.device_id == device,
                readings.c.received_at >= now - timedelta(seconds=60),
            ).order_by(readings.c.received_at.desc(), readings.c.id.desc()).limit(60)))
        if not rows or datetime.fromisoformat(rows[0]['received_at']) < now - timedelta(seconds=10):
            raise Conflict('Live data unavailable or stale')
        source = rows[0]['data_source']
        rows = [row for row in reversed(rows) if row['data_source'] == source]
        model = 'real' if source == 'hardware' and all(row['model_status'] == 'real' for row in rows) else 'demo'
        return {'source': source, 'model_status': model, 'readings': rows,
                'started_at': rows[0]['received_at'], 'ended_at': rows[-1]['received_at']}

    def start(self, device, source):
        with self.transaction(device) as db:
            if self._active(db, device):
                raise Conflict('Device already has an active session')
            last = self._latest(db, device)
            model = 'real' if last and last['data_source'] == source == 'hardware' and last['model_status'] == 'real' else 'demo'
            item = dict(id=str(uuid4()), device_id=device, source=source,
                        model_status=model, started_at=utc_now(), ended_at=None)
            db.execute(insert(sessions).values(**item))
            return self._serialize(db, item)

    def stop(self, device, session_id):
        with self.transaction(device) as db:
            item = self._session(db, device, session_id)
            if item['ended_at'] is None:
                db.execute(update(sessions).where(sessions.c.id == session_id).values(ended_at=utc_now()))

    def history(self, device):
        with self.transaction(device) as db:
            items = db.execute(select(sessions).where(sessions.c.device_id == device)
                               .order_by(sessions.c.started_at.desc())).mappings().all()
            return [self._serialize(db, item) for item in items]

    def detail(self, device, session_id):
        with self.transaction(device) as db:
            return self._serialize(db, self._session(db, device, session_id), detail=True)

    def remove(self, device, session_id):
        with self.transaction(device) as db:
            item = self._session(db, device, session_id)
            if item['ended_at'] is None:
                raise Conflict('End the session before deleting it')
            db.execute(delete(sessions).where(sessions.c.id == session_id))

    def prune(self, days):
        with self.lock, self.engine.begin() as db:
            db.execute(delete(readings).where(readings.c.session_id.is_(None),
                                              readings.c.received_at < utc_now() - timedelta(days=days)))

    def close(self):
        self.engine.dispose()
