import json
import os
from dataclasses import dataclass, field

from .telemetry import valid_id


@dataclass(frozen=True)
class Topic:
    device_id: str
    data_source: str = 'hardware'
    model_status: str = 'demo'

    def __post_init__(self):
        if not valid_id(self.device_id) or self.data_source not in ('hardware', 'simulation'):
            raise ValueError('Invalid MQTT topic mapping')
        if self.model_status not in ('demo', 'real') or (self.data_source == 'simulation' and self.model_status == 'real'):
            raise ValueError('Invalid model status')


@dataclass(frozen=True)
class Settings:
    database_url: str
    tokens: dict[str, str]
    origins: tuple[str, ...] = ('http://localhost:8080', 'http://127.0.0.1:8080')
    mqtt_host: str = ''
    mqtt_port: int = 8883
    mqtt_tls: bool = True
    mqtt_username: str = ''
    mqtt_password: str = ''
    topics: dict[str, Topic] = field(default_factory=dict)
    demo_device: str = ''
    unassigned_retention_days: int = 7
    gemini_key: str = ''
    gemini_model: str = 'gemini-3.5-flash-lite'

    def __post_init__(self):
        if not self.database_url or not self.tokens:
            raise ValueError('AURA_DATABASE_URL and AURA_DEVICE_TOKENS are required')
        if any(not valid_id(k) or not isinstance(v, str) or not v for k, v in self.tokens.items()):
            raise ValueError('Device token mapping must contain valid IDs and non-empty tokens')
        if self.demo_device and self.demo_device not in self.tokens:
            raise ValueError('Demo device must have a configured token')
        if self.mqtt_host and not self.topics:
            raise ValueError('Configure MQTT topics before enabling the collector')
        for name, topic in self.topics.items():
            if not name or '+' in name or '#' in name or topic.device_id not in self.tokens:
                raise ValueError('Use explicit MQTT topics mapped to authorized devices')
            if topic.device_id == self.demo_device:
                raise ValueError('Use a separate device ID for the server demo')
        if self.unassigned_retention_days < 1:
            raise ValueError('Retention must be at least one day')

    @classmethod
    def from_env(cls):
        return cls(
            database_url=os.getenv('AURA_DATABASE_URL', ''),
            tokens=json.loads(os.getenv('AURA_DEVICE_TOKENS', '{}')),
            origins=tuple(origin.strip() for origin in os.getenv(
                'AURA_CORS_ORIGINS', 'http://localhost:8080,http://127.0.0.1:8080'
            ).split(',') if origin.strip()),
            mqtt_host=os.getenv('AURA_MQTT_HOST', ''),
            mqtt_port=int(os.getenv('AURA_MQTT_PORT', '8883')),
            mqtt_tls=os.getenv('AURA_MQTT_TLS', 'true').lower() == 'true',
            mqtt_username=os.getenv('AURA_MQTT_USERNAME', ''),
            mqtt_password=os.getenv('AURA_MQTT_PASSWORD', ''),
            topics={name: Topic(**item) for name, item in json.loads(os.getenv('AURA_MQTT_TOPICS', '{}')).items()},
            demo_device=os.getenv('AURA_DEMO_DEVICE', ''),
            unassigned_retention_days=int(os.getenv('AURA_UNASSIGNED_RETENTION_DAYS', '7')),
            gemini_key=os.getenv('AURA_GEMINI_API_KEY', ''),
            gemini_model=os.getenv('AURA_GEMINI_MODEL', 'gemini-3.5-flash-lite'),
        )
