import hashlib
import re
import secrets
from datetime import timedelta, timezone
from uuid import uuid4

from sqlalchemy import insert, or_, select, text, update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert

from .escalation_schema import contacts, deliveries, invitations, telegram_updates
from .store import Conflict, NotFound, devices
from .telemetry import iso_utc


def utc(value):
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value


def upsert_ignore(db, table, values, keys):
    insert_for = pg_insert if db.dialect.name == 'postgresql' else sqlite_insert
    statement = insert_for(table).values(**values).on_conflict_do_nothing(index_elements=keys)
    return db.scalar(statement.returning(table.c[keys[0]]))


def at(table, *conditions):
    return select(table).where(*conditions)


def contact_for(db, device, contact_id):
    contact = db.execute(at(contacts, contacts.c.id == contact_id,
                            contacts.c.device_id == device)).mappings().one_or_none()
    if contact is None:
        raise NotFound('Kontak tidak ditemukan.')
    return contact


def public_contact(item):
    result = {key: item[key] for key in ('id', 'display_name', 'inviter_name', 'phone', 'status', 'is_primary')}
    return {**result, 'consented_at': iso_utc(item['consented_at']) if item['consented_at'] else None}


def verified(db, device):
    return db.execute(at(contacts, contacts.c.device_id == device, contacts.c.status == 'verified')
                      .order_by(contacts.c.is_primary.desc(), contacts.c.created_at, contacts.c.id)).mappings().all()


def set_primary(db, device, contact_id):
    db.execute(update(contacts).where(contacts.c.device_id == device,
                                      contacts.c.is_primary.is_(True)).values(is_primary=False))
    db.execute(update(contacts).where(contacts.c.id == contact_id).values(is_primary=True))


def revoke(db, contact, now):
    if contact['status'] == 'revoked':
        return
    key = contact['id']
    db.execute(update(contacts).where(contacts.c.id == key).values(
        status='revoked', chat_id=None, phone=None, is_primary=False, revoked_at=now))
    db.execute(update(invitations).where(invitations.c.contact_id == key).values(
        revoked_at=now, claimed_chat_id=None))
    db.execute(update(deliveries).where(deliveries.c.contact_id == key,
                                        deliveries.c.state == 'queued').values(
        state='canceled', last_error_code='consent_revoked'))
    remaining = verified(db, contact['device_id'])
    if contact['is_primary'] and remaining:
        set_primary(db, contact['device_id'], remaining[0]['id'])


class ContactBook:
    def __init__(self, store, settings, now):
        self.store = store
        self.config = settings.escalation
        self.devices = settings.tokens
        self.now = now

    def list(self, device):
        with self.store.transaction(device) as db:
            rows = db.execute(at(contacts, contacts.c.device_id == device)
                              .order_by((contacts.c.status != 'revoked').desc(),
                                        contacts.c.created_at.desc(), contacts.c.id).limit(100)).mappings()
            return [public_contact(row) for row in rows]

    def invite(self, device, fields=None, contact_id=None):
        now = self.now()
        with self.store.transaction(device) as db:
            if contact_id:
                contact = contact_for(db, device, contact_id)
                if contact['status'] != 'pending':
                    raise Conflict('Undangan ulang hanya untuk kontak pending.')
                db.execute(update(invitations).where(invitations.c.contact_id == contact_id,
                                                      invitations.c.revoked_at.is_(None)).values(
                    revoked_at=now, claimed_chat_id=None))
            else:
                active = db.execute(at(contacts, contacts.c.device_id == device,
                                       contacts.c.status != 'revoked')).all()
                if len(active) >= 3:
                    raise Conflict('Maksimum tiga kontak aktif atau pending.')
                contact_id = str(uuid4())
                contact = dict(id=contact_id, device_id=device, status='pending',
                               is_primary=False, created_at=now, consented_at=None, **fields)
                db.execute(insert(contacts).values(**contact))
            token = secrets.token_urlsafe(32)
            expiry = now + timedelta(minutes=15)
            db.execute(insert(invitations).values(
                id=str(uuid4()), contact_id=contact_id,
                token_hash=hashlib.sha256(token.encode()).hexdigest(), created_at=now, expires_at=expiry))
            return {'contact': public_contact(contact), 'expires_at': iso_utc(expiry),
                    'url': f'https://t.me/{self.config.username}?start={token}'}

    def edit(self, device, contact_id, fields):
        with self.store.transaction(device) as db:
            contact = contact_for(db, device, contact_id)
            if contact['status'] == 'revoked':
                raise Conflict('Kontak sudah dicabut.')
            make_primary = fields.pop('is_primary', False)
            if make_primary:
                if contact['status'] != 'verified':
                    raise Conflict('Kontak utama harus terverifikasi.')
                set_primary(db, device, contact_id)
            if fields:
                db.execute(update(contacts).where(contacts.c.id == contact_id).values(**fields))
            return public_contact(contact_for(db, device, contact_id))

    def remove(self, device, contact_id):
        with self.store.transaction(device) as db:
            revoke(db, contact_for(db, device, contact_id), self.now())

    def process_update(self, body):
        action = parse_update(body, self.config.username)
        if action is None:
            return None
        update_id, chat, command, value, callback = action
        now = self.now()
        with self.store.lock, self.store.engine.begin() as db:
            if db.dialect.name == 'postgresql':
                db.execute(text('SELECT pg_advisory_xact_lock(:chat)'), {'chat': -chat})
            if upsert_ignore(db, telegram_updates, dict(update_id=update_id, processed_at=now),
                             ['update_id']) is None:
                return None
            if command == 'stop':
                self._stop(db, chat, now)
                return ('sendMessage', dict(chat_id=chat, text='Semua langganan AURA-Sense untuk chat ini dicabut.'))
            if command == 'ack':
                result = self._acknowledge(db, chat, value, now)
            else:
                result = self._pair(db, chat, command, value, now)
            if callback:
                return ('answerCallbackQuery', dict(callback_query_id=callback, text=result))
            message = dict(chat_id=chat, text=result) if isinstance(result, str) else result
            return ('sendMessage', message)

    def _pair(self, db, chat, command, value, now):
        invalid = 'Undangan tidak tersedia. Minta tautan baru dari pengundang.'
        where = (invitations.c.token_hash == hashlib.sha256(value.encode()).hexdigest()
                 if command == 'start' else invitations.c.id == value)
        query = at(invitations, where)
        invite = db.execute(query).mappings().one_or_none()
        if not invite:
            return invalid
        device = db.scalar(select(contacts.c.device_id).where(contacts.c.id == invite['contact_id']))
        if device not in self.devices:
            return invalid
        db.execute(select(devices.c.id).where(devices.c.id == device).with_for_update()).one()
        invite = db.execute(query).mappings().one()
        contact = contact_for(db, device, invite['contact_id'])
        if (invite['consumed_at'] or invite['revoked_at'] or utc(invite['expires_at']) <= now
                or contact['status'] != 'pending' or invite['claimed_chat_id'] not in (None, chat)):
            return invalid
        if command == 'start':
            db.execute(update(invitations).where(invitations.c.id == invite['id']).values(claimed_chat_id=chat))
            return dict(chat_id=chat, text=(
                f"{contact['inviter_name']} mengundangmu menerima permintaan pendampingan dan pesan TEST dari AURA-Sense. "
                'Lokasi sekali ambil bisa disertakan dengan izin pengirim dan bisa disalin atau diteruskan. '
                'Gunakan /stop untuk mencabut semua langganan AURA-Sense di chat ini.'
            ), reply_markup={'inline_keyboard': [[
                {'text': 'Saya setuju menerima pesan', 'callback_data': f"consent:{invite['id']}"},
                {'text': 'Tolak', 'callback_data': f"decline:{invite['id']}"},
            ]]})
        if invite['claimed_chat_id'] != chat:
            return invalid
        if command == 'decline':
            revoke(db, contact, now)
            return 'Undangan ditolak.'
        existing = verified(db, device)
        if any(row['chat_id'] == chat for row in existing):
            return 'Chat ini sudah terdaftar untuk perangkat tersebut.'
        db.execute(update(contacts).where(contacts.c.id == contact['id']).values(
            status='verified', consented_at=now, chat_id=chat, is_primary=not existing))
        db.execute(update(invitations).where(invitations.c.id == invite['id']).values(
            consumed_at=now, claimed_chat_id=None))
        return 'Persetujuan tersimpan. Gunakan /stop kapan saja.'

    def _stop(self, db, chat, now):
        match = or_(contacts.c.chat_id == chat, contacts.c.id.in_(select(invitations.c.contact_id).where(
            invitations.c.claimed_chat_id == chat, invitations.c.revoked_at.is_(None))))
        device_ids = select(contacts.c.device_id).where(match)
        db.execute(select(devices.c.id).where(devices.c.id.in_(device_ids))
                   .order_by(devices.c.id).with_for_update()).all()
        for contact in db.execute(at(contacts, match)).mappings().all():
            revoke(db, contact, now)

    def _acknowledge(self, db, chat, delivery_id, now):
        query = at(deliveries, deliveries.c.id == delivery_id, deliveries.c.part == 'message')
        job = db.execute(query).mappings().one_or_none()
        if job:
            device = db.scalar(select(contacts.c.device_id).where(contacts.c.id == job['contact_id']))
            db.execute(select(devices.c.id).where(devices.c.id == device).with_for_update()).one()
            contact = contact_for(db, device, job['contact_id'])
            job = db.execute(query).mappings().one()
            if contact['chat_id'] == chat and contact['status'] == 'verified':
                if job['state'] in ('dispatching', 'api_accepted', 'uncertain', 'acknowledged'):
                    if not job['acknowledged_at']:
                        db.execute(update(deliveries).where(deliveries.c.id == delivery_id).values(
                            state='acknowledged', acknowledged_at=now))
                    return 'Konfirmasi bantuan tersimpan.'
        return 'Permintaan bantuan tidak tersedia untuk chat ini.'


def parse_update(body, username):
    def obj(value):
        return value if isinstance(value, dict) else {}

    update_id = body.get('update_id')
    if type(update_id) is not int or not 0 <= update_id < 2**63:
        return None
    callback = obj(body.get('callback_query'))
    message = obj(callback.get('message') if callback else body.get('message'))
    actor = obj((callback or message).get('from'))
    chat = obj(message.get('chat'))
    chat_id = chat.get('id')
    if (chat.get('type') != 'private' or type(chat_id) is not int
            or not 0 < chat_id < 2**52 or actor.get('id') != chat_id
            or actor.get('is_bot') is True):
        return None
    if callback:
        data, callback_id = callback.get('data'), callback.get('id')
        if not isinstance(data, str) or not isinstance(callback_id, str) or len(callback_id) > 128:
            return None
        match = re.fullmatch(r'(consent|decline|ack):([0-9a-f-]{36})', data)
        if match:
            return update_id, chat_id, match[1], match[2], callback_id
        return None
    value = message.get('text')
    if not isinstance(value, str):
        return None
    args = value.strip().split()
    command = args[0].lower().removesuffix(f'@{username.lower()}') if args else ''
    if command == '/start' and len(args) == 2 and re.fullmatch(r'[A-Za-z0-9_-]{43}', args[1]):
        return update_id, chat_id, 'start', args[1], None
    if command == '/stop' and len(args) == 1:
        return update_id, chat_id, 'stop', '', None
    return None
