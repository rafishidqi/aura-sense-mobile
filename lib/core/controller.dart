import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../data/gateway.dart';
import '../data/models.dart';

final auraProvider = ChangeNotifierProvider<AuraController>(
  (ref) => AuraController(Vault())..init(),
);

class AuraController extends ChangeNotifier {
  final Vault vault;
  final DateTime Function() now;
  AuraController(this.vault, {DateTime Function()? clock})
    : now = clock ?? DateTime.now;
  Settings config = const Settings();
  bool ready = false, setup = false, busy = false, loadingHistory = false;
  bool historyCached = false;
  bool? broker;
  String? fault, historyError;
  String model = 'demo';
  LinkState link = LinkState.offline;
  List<Reading> live = [];
  List<Session> history = [];
  List<Session> _cachedHistory = [];
  Future<void> _cacheWrites = Future.value();
  Session? active;
  Demo demo = Demo();
  int rejected = 0;
  int _generation = 0, _attempt = 0, _retry = 0, _historyEpoch = 0;
  bool _disposed = false;
  Timer? _beat, _backoff;
  WebSocketChannel? _socket;
  Api? api;
  Reading? get last => live.lastOrNull;
  bool get stale =>
      last != null && now().difference(last!.at) > const Duration(seconds: 10);
  Mood get mood {
    if (stale) return Mood.stale;
    if (link == LinkState.offline || broker == false) return Mood.disconnected;
    if (link != LinkState.connected) return Mood.waiting;
    return last?.mood ?? Mood.waiting;
  }

  bool get fresh =>
      !stale && last != null && link == LinkState.connected && broker != false;
  bool get confirmedUncertain =>
      last?.handler == 'CONFIRMED_PANIC' && (!fresh || !last!.canPredict);
  bool get simulated => config.simulation || last?.source == 'simulation';
  String get label => config.simulation
      ? 'SIMULASI'
      : switch (last?.source) {
          'simulation' => 'SIMULASI SERVER',
          'hardware' => 'ESP32',
          _ => 'SUMBER BELUM DIKENAL',
        };
  void emit() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    try {
      final saved = await vault.read();
      if (saved != null && !_disposed) await _activate(saved);
    } catch (_) {
      fault = 'Konfigurasi belum dapat dibaca. Atur kembali perangkat.';
    }
    ready = true;
    emit();
  }

  Future<void> configure(Settings s) async {
    if (!s.simulation && (urlError(s.url) != null || !validId(s.device))) {
      throw const FormatException();
    }
    final same =
        s.simulation == config.simulation &&
        s.url == config.url &&
        s.device == config.device &&
        s.token == config.token;
    final tokenRenewal =
        !s.simulation &&
        !config.simulation &&
        s.url == config.url &&
        s.device == config.device &&
        s.token != config.token;
    if (active != null && !same && !tokenRenewal) {
      throw StateError('Selesaikan sesi sebelum mengganti sumber.');
    }
    await vault.save(s);
    if (_disposed) return;
    if (setup && same) {
      config = s;
      emit();
      return;
    }
    // A fresh token can recover an expired session without switching devices.
    final pending = tokenRenewal ? active : null;
    await _activate(s);
    if (pending != null && historyError != null && config == s) {
      active = pending;
      emit();
    }
  }

  Future<void> _activate(Settings s) async {
    _reset();
    config = s;
    setup = true;
    fault = null;
    final gen = _generation;
    if (s.simulation) {
      link = LinkState.connected;
      demo = Demo();
      _advance();
    } else {
      api = Api(s);
      unawaited(connect());
    }
    _beat = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_generation != gen) return;
      if (config.simulation) {
        _advance();
      } else {
        emit();
      }
    });
    await reload();
  }

  void _reset() {
    _generation++;
    _attempt++;
    _historyEpoch++;
    _beat?.cancel();
    _backoff?.cancel();
    _socket?.sink.close();
    _socket = null;
    api?.close();
    api = null;
    _retry = 0;
    live = [];
    history = [];
    _cachedHistory = [];
    historyCached = false;
    broker = null;
    model = 'demo';
    rejected = 0;
    link = LinkState.offline;
    active = null;
    historyError = null;
  }

  void select(Scenario scenario) {
    if (!config.simulation) return;
    demo = Demo(scenario);
    if (scenario != Scenario.silence) _advance();
    emit();
  }

  void _advance() {
    final row = demo.next(now());
    if (row != null) {
      accept(row);
      if (active != null && active!.count >= 3600 && !busy) {
        unawaited(_autoFinish());
      }
    } else {
      emit();
    }
  }

  Future<void> _autoFinish() async {
    try {
      await toggleSession();
      fault = 'Batas satu jam simulasi tercapai. Sesi tersimpan.';
    } catch (_) {
      fault = 'Gagal menyimpan sesi simulasi.';
    }
    emit();
  }

  void accept(Reading r, {bool notify = true, Json? metadata}) {
    final previous = last;
    if ((!config.simulation && r.device != '' && r.device != config.device) ||
        r.at.isAfter(now().add(const Duration(seconds: 5)))) {
      rejected++;
      emit();
      return;
    }
    // A delayed frame must never change the source, broker flag or model.
    if (previous != null && !r.at.isAfter(previous.at)) return;
    if (metadata != null) {
      if (metadata['broker_connected'] is bool) {
        broker = metadata['broker_connected'];
      }
      model = r.model;
    }
    if (previous != null && previous.source != r.source) {
      live = [];
    }
    live.add(r);
    if (live.length > 600) live.removeAt(0);
    if (config.simulation && active != null) active!.readings.add(r);
    if (notify &&
        config.alerts &&
        fresh &&
        r.source == 'hardware' &&
        r.mood == Mood.confirmed &&
        (previous?.mood != Mood.confirmed || previous?.source != r.source)) {
      unawaited(vault.alert());
    }
    emit();
  }

  void ingest(Object? data, {bool snapshot = false}) {
    try {
      final raw = data is String ? jsonDecode(data) : data;
      if (raw is! Json) throw const FormatException();
      if (raw['type'] == 'connection') {
        broker = raw['broker_connected'] as bool?;
        emit();
        return;
      }
      final r = Reading.parse(raw, requireTime: !config.simulation || snapshot);
      if (r == null) throw const FormatException();
      if (!config.simulation && r.device != config.device) {
        throw const FormatException();
      }
      accept(r, notify: !snapshot, metadata: raw);
    } catch (_) {
      rejected++;
      emit();
    }
  }

  Future<void> connect() async {
    final client = api;
    if (client == null || _disposed) return;
    final a = ++_attempt;
    _backoff?.cancel();
    _socket?.sink.close();
    _socket = null;
    broker = null;
    link = LinkState.connecting;
    fault = null;
    emit();
    bool current() => !_disposed && a == _attempt;
    void fail(Object? error) {
      if (!current()) return;
      _attempt++;
      _socket?.sink.close();
      _socket = null;
      link = LinkState.offline;
      fault = error is DioExceptionForUi
          ? error.message
          : 'Koneksi terputus. Mencoba lagi otomatis.';
      _backoff = Timer(
        Duration(seconds: math.min(30, 1 << math.min(5, _retry++))),
        connect,
      );
      emit();
    }

    try {
      final r = await client.latest();
      if (!current()) return;
      if (r != null) ingest(r, snapshot: true);
      final pending = client.connect();
      final socket = await pending.timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          unawaited(
            pending.then<void>((s) {
              s.sink.close();
            }, onError: (_) {}),
          );
          throw TimeoutException('WebSocket');
        },
      );
      if (!current()) {
        socket.sink.close();
        return;
      }
      _socket = socket;
      link = LinkState.connected;
      fault = null;
      emit();
      if (!loadingHistory && historyError != null) unawaited(reload());
      socket.stream.listen(
        (data) {
          if (current()) {
            _retry = 0;
            ingest(data);
          }
        },
        onDone: () => fail(null),
        onError: (Object e) => fail(e),
        cancelOnError: true,
      );
    } catch (e) {
      if (current() && accessDenied(e)) {
        _historyEpoch++;
        loadingHistory = false;
        _cachedHistory = [];
        history = [];
        historyCached = false;
        historyError = explain(e);
        unawaited(_saveCache(config));
      }
      fail(DioExceptionForUi(explain(e)));
    }
  }

  Future<void> _saveCache(Settings scope) {
    final snapshot = List<Session>.of(_cachedHistory);
    _cacheWrites = _cacheWrites.then((_) async {
      try {
        await vault.writeHistory(scope, snapshot);
      } catch (_) {
        // An outdated on-disk snapshot should not survive a failed update.
        try {
          await vault.writeHistory(scope, []);
        } catch (_) {
          // Server history remains available if local storage is unavailable.
        }
      }
    });
    return _cacheWrites;
  }

  Future<List<Session>> _readCache(Settings scope) async {
    await _cacheWrites;
    try {
      return await vault.readHistory(scope);
    } catch (_) {
      return [];
    }
  }

  void _remember(Session session) {
    if (session.end == null) return;
    _cachedHistory = [
      session,
      ..._cachedHistory.where((s) => s.id != session.id),
    ]..sort((a, b) => b.start.compareTo(a.start));
    _cachedHistory = _cachedHistory.take(50).toList();
  }

  Future<void> _prefetchDetails(Api client, Settings scope, int ticket) async {
    for (final summary in List<Session>.of(_cachedHistory.take(6))) {
      if (_disposed || ticket != _historyEpoch) return;
      if (summary.hasCompleteReadings) continue;
      try {
        final detail = await client.detail(summary.id);
        if (_disposed || ticket != _historyEpoch) return;
        if (detail.end != null && detail.sameVersion(summary)) {
          _remember(detail);
          await _saveCache(scope);
        }
      } catch (e) {
        if (!_disposed && ticket == _historyEpoch && accessDenied(e)) {
          _historyEpoch++;
          loadingHistory = false;
          _cachedHistory = [];
          history = [];
          historyCached = false;
          historyError = explain(e);
          await _saveCache(scope);
          emit();
        }
        return;
      }
    }
  }

  Future<void> reload() async {
    final ticket = ++_historyEpoch;
    final scope = config;
    final client = api;
    loadingHistory = true;
    historyError = null;
    emit();
    try {
      if (!scope.simulation && _cachedHistory.isEmpty) {
        final saved = await _readCache(scope);
        if (_disposed || ticket != _historyEpoch) return;
        _cachedHistory = saved;
      }
      final items = scope.simulation
          ? await vault.demos()
          : await client!.history();
      if (_disposed || ticket != _historyEpoch) return;
      history = items;
      historyCached = false;
      if (!scope.simulation) {
        active = items.where((s) => s.end == null).firstOrNull;
        final previous = {for (final s in _cachedHistory) s.id: s};
        _cachedHistory = [
          for (final summary in items.where((s) => s.end != null).take(50))
            if (previous[summary.id]?.sameVersion(summary) == true)
              previous[summary.id]!
            else
              summary,
        ];
        await _saveCache(scope);
        if (!_disposed && ticket == _historyEpoch) {
          unawaited(_prefetchDetails(client!, scope, ticket));
        }
      }
    } catch (e) {
      if (_disposed || ticket != _historyEpoch) return;
      historyError = explain(e);
      if (!scope.simulation && accessDenied(e)) {
        history = [];
        _cachedHistory = [];
        historyCached = false;
        await _saveCache(scope);
      } else if (!scope.simulation && offlineCacheAllowed(e)) {
        history = _cachedHistory
            .map((s) => s.copy(cached: true, summary: true))
            .toList();
        historyCached = history.isNotEmpty;
      }
    } finally {
      if (ticket == _historyEpoch) {
        loadingHistory = false;
        emit();
      }
    }
  }

  Future<void> toggleSession() async {
    if (busy) return;
    final g = _generation;
    final s = active;
    busy = true;
    _historyEpoch++;
    loadingHistory = false;
    emit();
    try {
      if (s == null) {
        if (!fresh || last!.source == 'unknown') throw const FormatException();
        final t = now().toUtc();
        final next = config.simulation
            ? Session(
                id: 'sim-${t.microsecondsSinceEpoch}',
                device: 'sim-001',
                source: 'simulation',
                model: 'demo',
                start: t,
              )
            : await api!.start(last!.source);
        if (g == _generation) active = next;
      } else if (config.simulation) {
        final ended = s.finish(now().toUtc());
        final list = [ended, ...history].take(12).toList();
        await vault.writeDemos(list);
        if (g == _generation) {
          history = list;
          active = null;
        }
      } else {
        await api!.stop(s.id);
        if (g == _generation) {
          active = null;
          await reload();
        }
      }
    } finally {
      busy = false;
      emit();
    }
  }

  Future<Session> detail(Session s) async {
    if (config.simulation) return s;
    final scope = config, ticket = _historyEpoch, generation = _generation;
    try {
      final detail = await api!.detail(s.id);
      if (!_disposed && ticket == _historyEpoch && detail.end != null) {
        _remember(detail);
        await _saveCache(scope);
      }
      return detail;
    } catch (e) {
      if (_disposed || generation != _generation) rethrow;
      if (accessDenied(e) || missingSession(e)) {
        _historyEpoch++;
        loadingHistory = false;
        _cachedHistory = accessDenied(e)
            ? []
            : _cachedHistory.where((item) => item.id != s.id).toList();
        history = accessDenied(e)
            ? []
            : history.where((item) => item.id != s.id).toList();
        if (accessDenied(e)) {
          historyCached = false;
          historyError = explain(e);
        }
        await _saveCache(scope);
        emit();
      } else if (offlineCacheAllowed(e) && s.end != null) {
        final cached = _cachedHistory
            .where((item) => item.id == s.id && item.device == scope.device)
            .firstOrNull;
        if (cached != null) return cached.copy(cached: true);
      }
      rethrow;
    }
  }

  Future<void> remove(Session s) async {
    final generation = _generation, scope = config;
    final updated = history.where((e) => e.id != s.id).toList();
    if (config.simulation) {
      await vault.writeDemos(updated);
    } else {
      _historyEpoch++;
      loadingHistory = false;
      await api!.delete(s.id);
      if (_disposed || generation != _generation) return;
      _cachedHistory = _cachedHistory.where((e) => e.id != s.id).toList();
      await _saveCache(scope);
    }
    if (_disposed || generation != _generation) return;
    history = config.simulation
        ? updated
        : history.where((e) => e.id != s.id).toList();
    emit();
  }

  Future<void> clearHistoryCache() async {
    final scope = config;
    _historyEpoch++;
    loadingHistory = false;
    _cachedHistory = [];
    if (historyCached) history = [];
    historyCached = false;
    await _cacheWrites;
    await vault.writeHistory(scope, []);
    emit();
  }

  @override
  void dispose() {
    _disposed = true;
    _reset();
    super.dispose();
  }
}

class DioExceptionForUi {
  final String message;
  DioExceptionForUi(this.message);
}
