import asyncio
import json
import logging
import math
from collections import defaultdict

import paho.mqtt.client as mqtt

from .telemetry import inference_proof, iso_utc, normalize, utc_now


log = logging.getLogger(__name__)


class Collector:
    """A single writer for live telemetry, independent of connected clients."""

    def __init__(self, settings, store, now=utc_now):
        self.settings = settings
        self.store = store
        self.loop = asyncio.get_running_loop()
        self.subscribers = defaultdict(set)
        self.broker_connected = False
        self.broker_connected_since = None
        self.now = now
        self.incoming = asyncio.Queue(maxsize=1000)
        self.tasks = []
        self.mqtt = None
        self.episodes = None

    def broker_status(self, device):
        if any(topic.device_id == device for topic in self.settings.topics.values()):
            return self.broker_connected
        return None

    def connection(self, device):
        return {'type': 'connection', 'broker_connected': self.broker_status(device)}

    def publish(self, device, event):
        for queue in self.subscribers[device]:
            if queue.full():
                queue.get_nowait()
            queue.put_nowait(event)

    def subscribe(self, device):
        queue = asyncio.Queue(maxsize=600)
        self.subscribers[device].add(queue)
        return queue

    def unsubscribe(self, device, queue):
        self.subscribers[device].discard(queue)

    def set_broker(self, connected):
        if connected and not self.broker_connected:
            self.broker_connected_since = self.now()
        elif not connected:
            self.broker_connected_since = None
        self.broker_connected = connected
        for device in {topic.device_id for topic in self.settings.topics.values()}:
            self.publish(device, self.connection(device))

    def enqueue(self, row, received_at, proof=None):
        if self.incoming.full():
            log.warning('Collector queue full; dropped a telemetry frame')
            return
        self.incoming.put_nowait((row, received_at, proof))

    async def record(self, row, received_at, proof=None):
        observe = self.episodes.ingest if self.episodes else None
        await asyncio.to_thread(self.store.ingest, row, received_at, observe, proof)
        self.publish(row['device_id'], {**row, 'broker_connected': self.broker_status(row['device_id'])})

    async def consume(self):
        while True:
            row, received_at, proof = await self.incoming.get()
            try:
                await self.record(row, received_at, proof)
            except Exception:
                log.exception('Failed to persist telemetry')
            finally:
                self.incoming.task_done()

    async def demo(self):
        counter = 0
        phase_tick = 0
        fixture_duration = None
        while True:
            counter += 1
            phase_tick += 1
            confirmed = False
            if self.settings.escalation.fixture and self.episodes:
                try:
                    settings = await asyncio.to_thread(self.episodes.alerts.read_preferences, self.settings.demo_device)
                    duration = settings['alert_after_s']
                    if duration != fixture_duration or phase_tick >= duration + 35:
                        phase_tick = 0
                    fixture_duration = duration
                    confirmed = phase_tick >= 8
                except Exception:
                    log.error('Could not load escalation fixture duration')
            received_at = utc_now()
            frame = {
                'bpm': round(76 + 3 * math.sin(counter / 4), 1),
                'spo2': round(97.5 + 0.8 * math.sin(counter / 2), 1),
                'breath_hum': round(65 + 3 * math.sin(counter * 1.7), 1),
                'finger_contact': True,
                'handler_status': 'NORMAL',
                'ai_prediction': 'Normal_Active',
                'ai_confidence': None,
                'bme_temp': 30.5,
            }
            if confirmed:
                frame.update(handler_status='CONFIRMED_PANIC', ai_prediction='Acute_Panic',
                             quality_contract='fixture-v1', signal_valid=True, bme_ok=True,
                             prediction_age_ms=0, inference_seq=counter, inferred_at=iso_utc(received_at))
            proof = inference_proof(frame, 'fixture-v1') if confirmed else None
            row = normalize(frame, self.settings.demo_device, 'simulation', 'demo', received_at)
            self.enqueue(row, received_at, proof)
            await asyncio.sleep(1)

    async def retain(self):
        while True:
            try:
                await asyncio.to_thread(self.store.prune, self.settings.unassigned_retention_days)
            except Exception:
                log.exception('Telemetry retention failed')
            await asyncio.sleep(3600)

    def start(self):
        self.tasks = [asyncio.create_task(self.consume()), asyncio.create_task(self.retain())]
        if self.settings.demo_device:
            self.tasks.append(asyncio.create_task(self.demo()))
        if self.settings.mqtt_host:
            self.start_mqtt()

    def start_mqtt(self):
        client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
        client.reconnect_delay_set(min_delay=1, max_delay=30)
        if self.settings.mqtt_username:
            client.username_pw_set(self.settings.mqtt_username, self.settings.mqtt_password)
        if self.settings.mqtt_tls:
            client.tls_set()

        def on_connect(client, userdata, flags, reason_code, properties):
            if not reason_code.is_failure:
                client.subscribe([(topic, 1) for topic in self.settings.topics])
            else:
                self.loop.call_soon_threadsafe(self.set_broker, False)

        def on_subscribe(client, userdata, mid, reasons, properties):
            self.loop.call_soon_threadsafe(self.set_broker, bool(reasons) and all(not reason.is_failure for reason in reasons))

        def on_disconnect(client, userdata, flags, reason_code, properties):
            self.loop.call_soon_threadsafe(self.set_broker, False)

        def on_message(client, userdata, message):
            topic = self.settings.topics.get(message.topic)
            if topic is None or message.retain or message.dup or len(message.payload) > 65536:
                return
            received_at = utc_now()
            try:
                raw = json.loads(message.payload)
                row = normalize(raw, topic.device_id, topic.data_source,
                                topic.model_status, received_at)
                proof = inference_proof(raw, topic.quality_contract)
            except (ValueError, UnicodeError, RecursionError):
                log.warning('Rejected invalid MQTT telemetry')
                return
            self.loop.call_soon_threadsafe(self.enqueue, row, received_at, proof)

        client.on_connect = on_connect
        client.on_subscribe = on_subscribe
        client.on_disconnect = on_disconnect
        client.on_message = on_message
        client.connect_async(self.settings.mqtt_host, self.settings.mqtt_port, keepalive=30)
        client.loop_start()
        self.mqtt = client

    async def close(self):
        if self.mqtt:
            self.mqtt.disconnect()
            await asyncio.to_thread(self.mqtt.loop_stop)
        # Stop producers, then finish persisting accepted frames.
        for task in self.tasks[1:]:
            task.cancel()
        await asyncio.gather(*self.tasks[1:], return_exceptions=True)
        if self.tasks:
            await self.incoming.join()
            self.tasks[0].cancel()
            await asyncio.gather(self.tasks[0], return_exceptions=True)
