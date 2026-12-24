from sqlalchemy import (
    BigInteger, Boolean, CheckConstraint, Column, DateTime, Float, ForeignKey, Index, Integer,
    MetaData, String, Table, UniqueConstraint,
)

from .store import devices, sessions


metadata = MetaData()
time = DateTime(timezone=True)


def ident(name='id'):
    return Column(name, String(36), primary_key=True)


def device(primary_key=False):
    return Column('device_id', ForeignKey(devices.c.id), nullable=False, index=not primary_key,
                  primary_key=primary_key)


contacts = Table(
    'trusted_contacts', metadata, ident(), device(),
    Column('display_name', String(60), nullable=False),
    Column('inviter_name', String(60), nullable=False),
    Column('phone', String(20)),
    Column('chat_id', BigInteger),
    Column('status', String(16), nullable=False),
    Column('is_primary', Boolean, nullable=False),
    Column('created_at', time, nullable=False),
    Column('consented_at', time),
    Column('revoked_at', time),
)
active_chat = contacts.c.status == 'verified'
Index('trusted_unique_chat', contacts.c.device_id, contacts.c.chat_id, unique=True,
      postgresql_where=active_chat, sqlite_where=active_chat)
primary = contacts.c.is_primary.is_(True)
Index('trusted_one_primary', contacts.c.device_id, unique=True,
      postgresql_where=primary, sqlite_where=primary)
Index('trusted_chat_lookup', contacts.c.chat_id)

invitations = Table(
    'contact_invitations', metadata, ident(),
    Column('contact_id', ForeignKey(contacts.c.id), nullable=False, index=True),
    Column('token_hash', String(64), nullable=False, unique=True),
    Column('claimed_chat_id', BigInteger),
    Column('created_at', time, nullable=False),
    Column('expires_at', time, nullable=False),
    Column('consumed_at', time),
    Column('revoked_at', time),
)
preferences = Table(
    'escalation_preferences', metadata, device(primary_key=True),
    Column('auto_enabled', Boolean, nullable=False),
    Column('location_enabled', Boolean, nullable=False),
    Column('allow_unanswered', Boolean, nullable=False),
    Column('include_secondary', Boolean, nullable=False),
    Column('panic_duration_minutes', Integer, CheckConstraint('panic_duration_minutes BETWEEN 1 AND 30')),
    Column('updated_at', time, nullable=False),
)
episodes = Table(
    'panic_episodes', metadata, ident(), device(),
    Column('session_id', ForeignKey(sessions.c.id, ondelete='SET NULL')),
    Column('source', String(16), nullable=False),
    Column('state', String(16), nullable=False),
    Column('opened_at', time, nullable=False),
    Column('last_sample_at', time, nullable=False),
    Column('last_qualified_at', time),
    Column('last_sequence', BigInteger),
    Column('last_inference_at', time),
    Column('qualified_ms', Integer, nullable=False),
    Column('closed_at', time),
    Column('checkin_state', String(16), nullable=False),
    Column('checkin_deadline', time),
    Column('presented_at', time),
    Column('test_armed_at', time),
    Column('test_contact_id', ForeignKey(contacts.c.id)),
)
active = episodes.c.closed_at.is_(None)
Index('panic_one_active_source', episodes.c.device_id, episodes.c.source, unique=True,
      postgresql_where=active, sqlite_where=active)
Index('panic_checkin_deadline', episodes.c.checkin_state, episodes.c.checkin_deadline)

locations = Table(
    'location_snapshots', metadata, ident(), device(),
    Column('latitude', Float, nullable=False),
    Column('longitude', Float, nullable=False),
    Column('accuracy_m', Float, nullable=False),
    Column('captured_at', time, nullable=False),
    Column('consented_at', time, nullable=False),
    Column('expires_at', time, nullable=False, index=True),
)
alerts = Table(
    'alert_requests', metadata, ident(), device(),
    Column('episode_id', ForeignKey(episodes.c.id), index=True),
    Column('snapshot_id', ForeignKey(locations.c.id, ondelete='SET NULL')),
    Column('idempotency_key', String(96), nullable=False),
    Column('request_fingerprint', String(128), nullable=False),
    Column('reason', String(8), nullable=False),
    Column('source', String(16), nullable=False),
    Column('created_at', time, nullable=False),
    Column('canceled_at', time),
    Column('location_requested', Boolean, nullable=False),
    Column('test_confirmed', Boolean, nullable=False),
    UniqueConstraint('device_id', 'idempotency_key'),
)
auto = alerts.c.reason == 'auto'
Index('alert_one_auto_per_episode', alerts.c.episode_id, unique=True,
      postgresql_where=auto, sqlite_where=auto)
Index('alert_history_order', alerts.c.device_id, alerts.c.created_at, alerts.c.id)

deliveries = Table(
    'alert_deliveries', metadata, ident(),
    Column('alert_id', ForeignKey(alerts.c.id), nullable=False),
    Column('contact_id', ForeignKey(contacts.c.id), nullable=False, index=True),
    Column('contact_name', String(60), nullable=False),
    Column('part', String(8), nullable=False),
    Column('state', String(16), nullable=False),
    Column('attempt_count', Integer, nullable=False),
    Column('next_attempt_at', time, nullable=False),
    Column('dispatch_until', time),
    Column('provider_message_id', BigInteger),
    Column('last_error_code', String(32)),
    Column('accepted_at', time),
    Column('acknowledged_at', time),
    UniqueConstraint('alert_id', 'contact_id', 'part'),
)
Index('alert_dispatch_due', deliveries.c.state, deliveries.c.next_attempt_at)
attempts = Table(
    'alert_delivery_attempts', metadata,
    Column('delivery_id', ForeignKey(deliveries.c.id), primary_key=True),
    Column('number', Integer, primary_key=True),
    Column('started_at', time, nullable=False),
    Column('finished_at', time),
    Column('outcome', String(16)),
    Column('error_code', String(32)),
)
telegram_updates = Table(
    'telegram_updates', metadata,
    Column('update_id', BigInteger, primary_key=True, autoincrement=False),
    Column('processed_at', time, nullable=False, index=True),
)
