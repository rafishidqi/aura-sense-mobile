import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:aura_sense/data/gateway.dart';
import 'package:aura_sense/core/controller.dart';
import 'package:aura_sense/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_vault.dart';

void main() {
  late HttpServer server;
  late Settings cfg;
  final stamp = DateTime.utc(2026, 12, 23, 1, 30);
  final row = {
    'device_id': 'aura-001',
    'data_source': 'hardware',
    'received_at': stamp.toIso8601String(),
    'finger_contact': true,
    'bpm': 78,
    'spo2': 98,
    'breath_hum': 65.2,
    'handler_status': 'NORMAL',
    'ai_prediction': 'Normal_Active',
    'model_status': 'demo',
  };
  final session = {
    'device_id': 'aura-001',
    'source': 'hardware',
    'session_id': 'rec-01',
    'model_status': 'demo',
    'started_at': stamp.toIso8601String(),
    'ended_at': null,
    'reading_count': 1,
  };
  Future<void> respond(
    HttpRequest req,
    Object? body, [
    int status = 200,
  ]) async {
    req.response.statusCode = status;
    if (body != null) {
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(body));
    }
    await req.response.close();
  }

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    cfg = Settings(
      simulation: false,
      url: 'http://127.0.0.1:${server.port}',
      token: 'test-only',
    );
  });
  tearDown(() async => server.close(force: true));
  test(
    'REST contract, session CRUD and assistant send only scoped data',
    () async {
      final api = Api(cfg);
      addTearDown(api.close);
      final calls = <String>[];
      final finished = {
        ...session,
        'ended_at': stamp.add(const Duration(seconds: 1)).toIso8601String(),
      };
      server.listen((req) async {
        expect(req.headers.value('authorization'), 'Bearer test-only');
        final key = '${req.method} ${req.uri.path}';
        calls.add(key);
        final raw = await utf8.decoder.bind(req).join();
        final body = raw.isEmpty ? req.uri.queryParameters : jsonDecode(raw);
        expect(body['device_id'], 'aura-001');
        switch (key) {
          case 'GET /v1/telemetry/latest':
            await respond(req, row);
          case 'POST /v1/sessions':
            expect(body['source'], 'hardware');
            await respond(req, session, 201);
          case 'PATCH /v1/sessions/rec-01':
            expect(body['status'], 'ended');
            await respond(req, null, 204);
          case 'GET /v1/sessions':
            await respond(req, {
              'items': [finished],
            });
          case 'GET /v1/sessions/rec-01':
            await respond(req, {
              ...finished,
              'readings': [row],
            });
          case 'POST /v1/assistant':
            expect(body, {
              'device_id': 'aura-001',
              'session_id': 'rec-01',
              'intent': 'summary',
              'consent': true,
            });
            await respond(req, {'answer': 'Satu pembacaan.'});
          case 'DELETE /v1/sessions/rec-01':
            await respond(req, null, 204);
          default:
            await respond(req, null, 404);
        }
      });
      expect(Reading.parse(await api.latest())!.bpm, 78);
      final s = await api.start('hardware');
      await api.stop(s.id);
      expect((await api.history()).single.end, isNotNull);
      final d = await api.detail(s.id);
      expect(d.readings.single.mood, Mood.normal);
      expect(calls, hasLength(5));
      expect(await api.ask(d, 'summary'), 'Satu pembacaan.');
      await api.delete(d.id);
      expect(calls, hasLength(7));
    },
  );
  test(
    'WebSocket disconnect, automatic reconnect and duplicate snapshot',
    () async {
      final v = TestVault();
      final c = AuraController(
        v,
        clock: () => stamp.add(const Duration(seconds: 1)),
      );
      final reconnected = Completer<void>();
      final sockets = <WebSocket>[];
      addTearDown(() async {
        c.dispose();
        for (final s in sockets) {
          await s.close();
        }
      });
      c.addListener(() {
        if (c.last?.bpm == 80 && !reconnected.isCompleted) {
          reconnected.complete();
        }
      });
      server.listen((req) async {
        expect(req.headers.value('authorization'), 'Bearer test-only');
        expect(req.uri.queryParameters['device_id'], 'aura-001');
        switch (req.uri.path) {
          case '/v1/sessions':
            await respond(req, []);
          case '/v1/telemetry/latest':
            await respond(req, row);
          case '/v1/telemetry/live':
            final s = await WebSocketTransformer.upgrade(req);
            sockets.add(s);
            s.listen((_) => fail('Client must not send actuator commands'));
            s.add(jsonEncode({'type': 'connection', 'broker_connected': true}));
            if (sockets.length == 1) {
              s.add(jsonEncode(row));
              await s.close();
            } else {
              s.add(
                jsonEncode({
                  ...row,
                  'bpm': 80,
                  'received_at': stamp
                      .add(const Duration(seconds: 1))
                      .toIso8601String(),
                }),
              );
            }
          default:
            await respond(req, null, 404);
        }
      });
      await c.configure(cfg);
      await reconnected.future.timeout(const Duration(seconds: 8));
      expect(c.live, hasLength(2));
      expect(c.broker, true);
      expect(c.link, LinkState.connected);
      expect(sockets, hasLength(2));
    },
  );
  test('Empty response, denied token and wrong device are handled', () async {
    final api = Api(cfg);
    addTearDown(api.close);
    server.listen((req) async {
      switch (req.uri.path) {
        case '/v1/telemetry/latest':
          await respond(req, null, 204);
        case '/v1/sessions':
          await respond(req, [
            {...session, 'device_id': 'other'},
          ]);
        default:
          await respond(req, null, 403);
      }
    });
    expect(await api.latest(), isNull);
    await expectLater(api.history(), throwsFormatException);
    await expectLater(
      api.stop('rec-01'),
      throwsA(predicate<Object>((e) => explain(e).contains('Token ditolak'))),
    );
  });
}
