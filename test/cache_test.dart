import 'package:aura_sense/core/controller.dart';
import 'package:aura_sense/data/gateway.dart';
import 'package:aura_sense/data/models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_vault.dart';

class CacheApi extends Api {
  final List<Session> sessions;
  int? status;
  bool offline = false;
  CacheApi(super.config, this.sessions);

  void check() {
    final request = RequestOptions(path: '/v1/sessions');
    if (offline) {
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.connectionError,
      );
    }
    if (status != null) {
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.badResponse,
        response: Response(requestOptions: request, statusCode: status),
      );
    }
  }

  @override
  Future<List<Session>> history() async {
    check();
    return sessions.map((s) => s.copy(summary: true)).toList();
  }

  @override
  Future<Session> detail(String id) async {
    check();
    return sessions.firstWhere((s) => s.id == id);
  }

  @override
  Future<void> delete(String id) async {
    check();
    sessions.removeWhere((s) => s.id == id);
  }
}

void main() {
  test(
    'Server history and detail survive offline restart, isolate scope and invalidate on denial/delete',
    () async {
      final vault = TestVault();
      const config = Settings(
        simulation: false,
        url: 'https://example.invalid',
        device: 'sim-001',
        token: 'test-a',
      );
      final now = DateTime.utc(2026, 12, 23);
      final session = Session(
        id: 'server-1',
        device: 'sim-001',
        source: 'simulation',
        model: 'demo',
        start: now,
        end: now.add(const Duration(seconds: 1)),
        readings: [Demo().next(now)!],
      );
      final data = [session];
      final first = AuraController(vault)
        ..config = config
        ..api = CacheApi(config, data);
      await first.reload();
      await first.detail(first.history.single);
      first.dispose();

      final remote = CacheApi(config, data)..offline = true;
      final second = AuraController(vault)
        ..config = config
        ..api = remote;
      addTearDown(second.dispose);
      await second.reload();
      expect(second.historyCached, true);
      expect(second.active, isNull);
      final offline = await second.detail(second.history.single);
      expect(offline.cached, true);
      expect(offline.hasCompleteReadings, true);
      expect(offline.csv(), session.csv());
      expect(await vault.readHistory(config.copy(token: 'test-b')), isEmpty);

      remote.offline = false;
      await second.remove(session);
      expect(await vault.readHistory(config), isEmpty);
      remote.offline = true;
      await second.reload();
      expect(second.history, isEmpty);

      data.add(session);
      remote.offline = false;
      await second.reload();
      await second.detail(session);
      remote.status = 403;
      await second.reload();
      expect(second.history, isEmpty);
      expect(await vault.readHistory(config), isEmpty);
    },
  );
}
