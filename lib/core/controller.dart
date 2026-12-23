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
  bool? broker;
  String? fault, historyError;
  String model = 'demo';
  LinkState link = LinkState.offline;
  List<Reading> live = [];
  List<Session> history = [];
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
      model = metadata['model_status'] == 'real' && r.source == 'hardware'
          ? 'real'
          : 'demo';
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
      final r = Reading.parse(raw, requireTime: snapshot);
      if (r == null) throw const FormatException();
      if (r.device.isNotEmpty && r.device != config.device) {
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
      fail(DioExceptionForUi(explain(e)));
    }
  }

  Future<void> reload() async {
    final ticket = ++_historyEpoch;
    loadingHistory = true;
    historyError = null;
    emit();
    try {
      final items = config.simulation
          ? await vault.demos()
          : await api!.history();
      if (_disposed || ticket != _historyEpoch) return;
      history = items;
      if (!config.simulation) {
        active = items.where((s) => s.end == null).firstOrNull;
      }
    } catch (e) {
      if (ticket == _historyEpoch) historyError = explain(e);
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

  Future<Session> detail(Session s) async =>
      config.simulation ? s : await api!.detail(s.id);
  Future<void> remove(Session s) async {
    final updated = history.where((e) => e.id != s.id).toList();
    if (config.simulation) {
      await vault.writeDemos(updated);
    } else {
      await api!.delete(s.id);
    }
    history = updated;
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
