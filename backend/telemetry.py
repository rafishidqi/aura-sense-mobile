import math
import re
from datetime import datetime, timezone


HANDLERS = {'NO_CONTACT', 'WARMING_UP', 'NORMAL', 'PENDING_PANIC', 'CONFIRMED_PANIC', 'DOUBTFUL_PANIC'}
PREDICTIONS = {'Normal_Active', 'Acute_Panic', 'Recovery'}
ID_PATTERN = r'^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$'


def valid_id(value):
    return isinstance(value, str) and re.fullmatch(ID_PATTERN, value) is not None


def utc_now():
    return datetime.now(timezone.utc)


def iso_utc(value):
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc).isoformat().replace('+00:00', 'Z')


def number(value):
    if type(value) in (int, float):
        try:
            if math.isfinite(value):
                return float(value)
        except OverflowError:
            pass
    return None


def inference_proof(raw, contract):
    if not contract or raw.get('quality_contract') != contract:
        return None
    age = number(raw.get('prediction_age_ms'))
    sequence = raw.get('inference_seq')
    if (raw.get('signal_valid') is not True or raw.get('bme_ok') is not True
            or age is None or not 0 <= age <= 2000
            or type(sequence) is not int or not 0 <= sequence < 2**63):
        return None
    try:
        inferred = datetime.fromisoformat(raw.get('inferred_at'))
        if inferred.utcoffset() is not None:
            return (sequence, inferred.astimezone(timezone.utc))
    except (ValueError, TypeError, OverflowError):
        pass
    return None


def normalize(raw, device_id, data_source, model_status, received_at):
    """Validate sensor data and attach trusted collector metadata."""
    if not isinstance(raw, dict) or raw.get('retained') is True or raw.get('retain') is True:
        raise ValueError('Invalid or retained payload')
    if raw.get('device_id', device_id) != device_id or raw.get('data_source', data_source) != data_source:
        raise ValueError('Payload identity does not match the configured source')
    bpm, spo2, humidity = (number(raw.get(key)) for key in ('bpm', 'spo2', 'breath_hum'))
    contact = raw.get('finger_contact', raw.get('wristband_worn'))
    if 'finger_contact' in raw and 'wristband_worn' in raw and raw['finger_contact'] != raw['wristband_worn']:
        raise ValueError('Conflicting finger contact aliases')
    if bpm is None or bpm < 0 or spo2 is None or not 0 <= spo2 <= 100 or humidity is None or not 0 <= humidity <= 100 or type(contact) is not bool:
        raise ValueError('Invalid sensor values or finger contact')
    handler, prediction = raw.get('handler_status'), raw.get('ai_prediction')
    confidence = number(raw.get('ai_confidence'))
    return {
        **({'mode': 'active'} if raw.get('mode') == 'active' else {}),
        'device_id': device_id,
        'data_source': data_source,
        'model_status': model_status,
        'received_at': iso_utc(received_at),
        'bpm': bpm,
        'spo2': spo2,
        'breath_hum': humidity,
        'finger_contact': contact,
        'handler_status': handler if isinstance(handler, str) and handler in HANDLERS else 'UNKNOWN',
        'ai_prediction': prediction if isinstance(prediction, str) and prediction in PREDICTIONS else None,
        'ai_confidence': confidence if confidence is not None and 0 <= confidence <= 1 else None,
        'bme_temp': number(raw.get('bme_temp', raw.get('room_temp'))),
    }
