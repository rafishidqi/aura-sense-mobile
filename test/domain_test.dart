import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:aura_sense/core/controller.dart';
import 'package:aura_sense/data/models.dart';
import 'package:aura_sense/data/gateway.dart';
import 'test_vault.dart';

void main() {
  final start = DateTime.utc(2026, 12, 23);
  final payload = <String, dynamic>{
    'device_id': 'aura-001',
    'wristband_worn': true,
    'bpm': 75,
    'spo2': 98,
    'breath_hum': 63.7,
    'handler_status': 'NORMAL',
    'ai_prediction': 'Normal_Active',
    'ai_confidence': .93,
    'room_temp': 31,
    'data_source': 'hardware',
  };
  test('ESP32 v3, aliases and no signal', () {
    final r = Reading.parse(payload)!;
    expect(
      [r.mood, r.temp, r.confidence, r.value(2)],
      [Mood.normal, 31, .93, 63.7],
    );
    final missing = Reading.parse({...payload, 'wristband_worn': false})!;
    expect(missing.value(0), null);
    expect(missing.value(1), null);
    expect(missing.mood, Mood.contact);
    expect(Reading.parse({...payload, 'bpm': 0})!.value(0), null);
    expect(Reading.parse({...payload, 'spo2': 0})!.value(1), null);
  });
  test('Reject malformed, missing and retained data', () {
    for (final invalid in <dynamic>[
      {},
      null,
      [],
      {...payload, 'finger_contact': 'true'},
      {...payload, 'finger_contact': false},
      {...payload, 'spo2': double.nan},
      {...payload, 'bpm': -1},
      {...payload, 'retain': true},
      {...payload, 'breath_hum': null},
      {...payload, 'device_id': '=cmd'},
    ]) {
      expect(Reading.parse(invalid), isNull);
    }
    final r = Reading.parse({
      ...payload,
      'ai_prediction': 'Sleep',
      'data_source': 'fake',
      'handler_status': '?',
      'ai_confidence': 1.2,
    })!;
    expect(
      [r.prediction, r.confidence, r.mood, r.source],
      [null, null, Mood.unknown, 'unknown'],
    );
  });
  test('Demo sequence respects handler transitions', () {
    final d = Demo(Scenario.alert);
    final samples = List.generate(
      14,
      (i) => d.next(start.add(Duration(seconds: i)))!,
    );
    expect(
      samples.take(3).every((r) => r.mood == Mood.warm && r.prediction == null),
      true,
    );
    expect(samples.skip(3).take(10).every((r) => r.mood == Mood.pending), true);
    expect(samples.last.mood, Mood.confirmed);
    for (final (s, m) in [
      (Scenario.uncertain, Mood.uncertain),
      (Scenario.recovery, Mood.recovery),
      (Scenario.normal, Mood.normal),
      (Scenario.lost, Mood.contact),
    ]) {
      final demo = Demo(s)..counter = 13;
      expect(demo.next(start)!.mood, m);
    }
  });
  test('Breathing cycle and exact boundaries', () {
    expect(breathPhase(Duration.zero).left, 4);
    expect(
      breathPhase(const Duration(milliseconds: 3999)).label,
      'Tarik napas',
    );
    expect(breathPhase(const Duration(seconds: 4)).label, 'Embuskan');
    expect(breathPhase(const Duration(seconds: 4)).left, 6);
    expect(breathPhase(const Duration(seconds: 7)).progress, .5);
    expect(breathPhase(const Duration(milliseconds: 9999)).label, 'Embuskan');
    expect(breathPhase(const Duration(seconds: 10)).progress, 0);
  });
  test(
    'Confirmed handler stays distinct from invalid PPG or uncertain BME',
    () {
      final invalid = Reading.parse({
        ...payload,
        'bpm': 0,
        'spo2': 0,
        'handler_status': 'CONFIRMED_PANIC',
        'ai_prediction': null,
      })!;
      expect(invalid.handler, 'CONFIRMED_PANIC');
      expect(invalid.mood, Mood.signal);
      final bme = Reading.parse({
        ...payload,
        'breath_hum': 0,
        'room_temp': 0,
        'handler_status': 'CONFIRMED_PANIC',
      })!;
      expect(bme.humidityAvailable, false);
      expect(bme.value(2), null);
      expect(bme.canPredict, false);
      expect(bme.handler, 'CONFIRMED_PANIC');
      expect(
        Reading.parse({...payload, 'model_status': 'real'})!.model,
        'real',
      );
      expect(
        Reading.parse({
          ...payload,
          'model_status': 'real',
          'data_source': 'simulation',
        })!.model,
        'demo',
      );
    },
  );
  test('No duplicate updates or false alerts. Stale after 10 seconds', () {
    final v = TestVault();
    var t = start;
    final c = AuraController(v, clock: () => t)
      ..config = const Settings(simulation: false, alerts: true)
      ..link = LinkState.connected;
    addTearDown(c.dispose);
    c.ingest('{');
    c.ingest({...payload, 'device_id': 'other'});
    expect(c.rejected, 2);
    for (var i = 0; i < 3; i++) {
      final row = {
        ...payload,
        'handler_status': 'CONFIRMED_PANIC',
        'received_at': t.toIso8601String(),
      };
      c.ingest(jsonEncode(row));
      c.ingest(row);
      if (i < 2) t = t.add(const Duration(seconds: 1));
    }
    expect(v.alerts, 1);
    expect(c.live.length, 3);
    t = t.add(const Duration(seconds: 10));
    expect(c.stale, false);
    t = t.add(const Duration(milliseconds: 1));
    expect(c.mood, Mood.stale);
    c.ingest({
      ...payload,
      'data_source': 'simulation',
      'received_at': t.toIso8601String(),
    });
    expect(c.live.length, 1);
    expect(c.simulated, true);
  });
  test(
    '1800 generated ticks, bounded chart, persistent session, CSV and removal',
    () async {
      final v = TestVault();
      var t = start;
      final c = AuraController(v, clock: () => t);
      await c.configure(const Settings());
      await c.toggleSession();
      for (int i = 0; i < 1800; i++) {
        t = t.add(const Duration(seconds: 1));
        c.accept(c.demo.next(t)!);
      }
      await c.toggleSession();
      expect(c.live.length, 600);
      c.dispose();
      final again = AuraController(v, clock: () => t);
      addTearDown(again.dispose);
      await again.init();
      final s = again.history.single;
      expect(s.count, 1800);
      expect(s.csv().trim().split('\r\n').length, 1801);
      expect(s.csv().split('\r\n')[1].split(',').length, 13);
      await again.remove(s);
      expect(await v.demos(), isEmpty);
    },
  );
  test('Reject mixed origins in history and credentials in URLs', () {
    expect(urlError('https://api.example.org'), isNull);
    expect(urlError('https://name:pass@api.example.org'), isNotNull);
    expect(urlError('http://example.org'), isNotNull);
    final bad = Session(
      id: 'sim-a',
      device: 'aura-001',
      source: 'simulation',
      model: 'demo',
      start: start,
      readings: [Reading.parse(payload)!],
    ).toJson();
    expect(() => Session.fromJson(bad, detail: true), throwsFormatException);
  });
}
