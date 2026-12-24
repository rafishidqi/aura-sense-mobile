import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'csv_download.dart';
import 'models.dart';
import 'socket.dart';

String? urlError(String value) {
  final u = Uri.tryParse(value.trim());
  if (u == null ||
      !u.hasAuthority ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment ||
      u.pathSegments.contains('..')) {
    return 'Isi URL dasar server tanpa token, query, atau fragmen.';
  }
  if (u.scheme == 'https') return null;
  if (kDebugMode &&
      u.scheme == 'http' &&
      ['localhost', '127.0.0.1', '10.0.2.2'].contains(u.host)) {
    return null;
  }
  return 'Gunakan alamat HTTPS untuk perangkat ini.';
}

String explain(Object e) {
  if (e is DioException) {
    return switch (e.response?.statusCode) {
      401 || 403 => 'Token ditolak. Periksa izin perangkat.',
      404 => 'Perangkat, sesi, atau endpoint tidak ditemukan.',
      409 =>
        e.requestOptions.path == '/v1/assistant'
            ? 'Data untuk asisten belum tersedia atau sudah tertunda.'
            : 'Sesi berubah. Muat ulang riwayat.',
      503 when e.requestOptions.path == '/v1/assistant' =>
        'Gemini belum dikonfigurasi di backend.',
      502 when e.requestOptions.path == '/v1/assistant' =>
        'Asisten Gemini sedang tidak tersedia. Coba lagi nanti.',
      _ => 'Server belum bisa dihubungi. Periksa URL dan jaringan.',
    };
  }
  if (e is FormatException || e is TypeError) {
    return 'Format data server tidak sesuai kontrak.';
  }
  if (e is PlatformException) {
    return 'Operasi di perangkat gagal. Periksa izin dan ruang penyimpanan.';
  }
  return 'Operasi gagal. Coba hubungkan ulang.';
}

bool accessDenied(Object error) =>
    error is DioException && [401, 403].contains(error.response?.statusCode);

bool missingSession(Object error) =>
    error is DioException && error.response?.statusCode == 404;

bool offlineCacheAllowed(Object error) =>
    error is DioException &&
    (error.response?.statusCode != null
        ? error.response!.statusCode! >= 500
        : const {
            DioExceptionType.connectionError,
            DioExceptionType.connectionTimeout,
            DioExceptionType.sendTimeout,
            DioExceptionType.receiveTimeout,
            DioExceptionType.unknown,
          }.contains(error.type));

class Vault {
  final _storage = const FlutterSecureStorage();
  static const _channel = MethodChannel('id.madeinstm.aura_sense/device');
  Future<Settings?> read() async {
    final raw = await _storage.read(key: 'connection');
    return raw == null ? null : Settings.fromJson(jsonDecode(raw));
  }

  Future<void> save(Settings s) =>
      _storage.write(key: 'connection', value: jsonEncode(s.toJson()));
  Future<List<Session>> demos() async {
    final raw = await _storage.read(key: 'simulations');
    return raw == null
        ? []
        : [for (final j in jsonDecode(raw)) Session.fromJson(j, detail: true)];
  }

  Future<void> writeDemos(List<Session> data) => _storage.write(
    key: 'simulations',
    value: jsonEncode(data.map((e) => e.toJson()).toList()),
  );

  String historyKey(Settings s) =>
      'history-${sha256.convert(utf8.encode(jsonEncode([s.url.replaceFirst(RegExp(r'/+$'), ''), s.device, s.token])))}';

  Future<List<Session>> readHistory(Settings s) async {
    final raw = await _storage.read(key: historyKey(s));
    if (raw == null) return [];
    return [
      for (final item in jsonDecode(raw)) Session.fromJson(item),
    ].where((item) => item.device == s.device && item.end != null).toList();
  }

  Future<void> writeHistory(Settings s, List<Session> data) async {
    if (data.isEmpty) {
      await _storage.delete(key: historyKey(s));
      return;
    }
    // Bound encrypted local storage, especially on browsers. Keep summaries
    // for large sessions so the full recording can be fetched when online.
    var remainingBytes = 1024 * 1024;
    final items = <Json>[];
    for (final item
        in data
            .where((item) => item.end != null && item.device == s.device)
            .take(50)) {
      final detail = item.toJson();
      final bytes = utf8.encode(jsonEncode(detail)).length;
      if (item.hasCompleteReadings && bytes <= remainingBytes) {
        items.add(detail);
        remainingBytes -= bytes;
      } else {
        items.add(item.copy(summary: true).toJson());
      }
    }
    await _storage.write(key: historyKey(s), value: jsonEncode(items));
  }

  Future<bool> export(Session session) async {
    final name = 'aura-${session.id}.csv';
    final csv = session.csv();
    if (kIsWeb) return downloadCsv(name, csv);
    return await _channel.invokeMethod<bool>('save', {
          'name': name,
          'csv': csv,
        }) ??
        false;
  }

  Future<bool> permission() async =>
      !kIsWeb && (await _channel.invokeMethod<bool>('permission') ?? false);
  Future<void> alert() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('notify');
    } on PlatformException {
      return;
    }
  }

  Future<Json?> supportLocation() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final snapshot = await _channel.invokeMapMethod<String, dynamic>(
        'supportLocation',
      );
      if (snapshot == null) return null;
      final captured = snapshot.remove('captured_ms') as int;
      return {
        ...snapshot,
        'captured_at': DateTime.fromMillisecondsSinceEpoch(
          captured,
          isUtc: true,
        ).toIso8601String(),
      };
    } on PlatformException {
      return null;
    }
  }

  Future<bool> shareInvitation(String url) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    return await _channel.invokeMethod<bool>('shareInvitation', {'url': url}) ??
        false;
  }

  Future<bool> dialSupport(String? phone) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    return await _channel.invokeMethod<bool>('dialSupport', {'phone': phone}) ??
        false;
  }

  Future<Json?> readSupportPhone(Settings scope) async {
    final raw = await _storage.read(key: 'support-phone-${historyKey(scope)}');
    if (raw == null) return null;
    final item = jsonDecode(raw) as Json;
    final expiry = DateTime.tryParse(item['expires_at'] as String);
    if (expiry != null && expiry.isAfter(DateTime.now())) return item;
    await writeSupportPhone(scope, null);
    return null;
  }

  Future<void> writeSupportPhone(Settings scope, Json? contact) async {
    final key = 'support-phone-${historyKey(scope)}';
    if (contact == null || contact['phone'] == null) {
      await _storage.delete(key: key);
    } else {
      await _storage.write(
        key: key,
        value: jsonEncode({
          'display_name': contact['display_name'],
          'phone': contact['phone'],
          'expires_at': DateTime.now()
              .add(const Duration(days: 1))
              .toIso8601String(),
        }),
      );
    }
  }
}

class Api {
  final Settings config;
  final Dio _dio;
  Api(this.config)
    : _dio = Dio(
        BaseOptions(
          baseUrl: config.url.replaceFirst(RegExp(r'/+$'), ''),
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 14),
          sendTimeout: const Duration(seconds: 10),
          followRedirects: false,
          headers: {
            if (config.token.isNotEmpty)
              'Authorization': 'Bearer ${config.token}',
          },
        ),
      ) {
    if (urlError(config.url) != null || !validId(config.device)) {
      throw const FormatException();
    }
  }
  Map<String, String> get query => {'device_id': config.device};
  Future<Json?> latest() async {
    final result = await _dio.get(
      '/v1/telemetry/latest',
      queryParameters: query,
    );
    if (result.statusCode == 204) return null;
    if (result.data is! Json) throw const FormatException();
    return result.data;
  }

  Future<WebSocketChannel> connect() => _open('/v1/telemetry/live');

  Future<WebSocketChannel> supportEvents() =>
      _open('/v1/events/live', timeout: const Duration(seconds: 7));

  Future<WebSocketChannel> _open(String path, {Duration? timeout}) async {
    final url = Uri.parse('${_dio.options.baseUrl}$path');
    final socket = openSocket(
      url.replace(
        scheme: url.scheme == 'https' ? 'wss' : 'ws',
        queryParameters: query,
      ),
      config.token,
    );
    try {
      await (timeout == null ? socket.ready : socket.ready.timeout(timeout));
    } catch (_) {
      if (timeout != null) unawaited(socket.sink.close());
      rethrow;
    }
    return socket;
  }

  Future<Json> support(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, dynamic> parameters = const {},
  }) async {
    final hasBody = method == 'POST' || method == 'PATCH';
    final result = await _dio.request(
      '/v1/$path',
      options: Options(method: method),
      queryParameters: hasBody ? null : {...query, ...parameters},
      data: hasBody ? {...?body, ...query} : null,
    );
    if (result.statusCode == 204) return {};
    if (result.data is! Json) throw const FormatException();
    return result.data;
  }

  Session _session(dynamic j, {bool detail = false}) {
    final s = Session.fromJson(j, detail: detail);
    if (s.device != config.device) throw const FormatException();
    return s;
  }

  Future<List<Session>> history() async {
    final res = await _dio.get('/v1/sessions', queryParameters: query);
    final items = res.data is Json ? res.data['items'] : res.data;
    if (items is! List) throw const FormatException();
    return items.map((j) => _session(j)).toList()
      ..sort((a, b) => b.start.compareTo(a.start));
  }

  Future<Session> detail(String id) async {
    final res = await _dio.get('/v1/sessions/$id', queryParameters: query);
    final item = _session(res.data, detail: true);
    if (item.id != id) throw const FormatException();
    return item;
  }

  Future<Session> start(String source) async {
    final result = await _dio.post(
      '/v1/sessions',
      data: {...query, 'source': source},
    );
    final s = _session(result.data);
    if (s.end != null || s.source != source) throw const FormatException();
    return s;
  }

  Future<void> stop(String id) async {
    await _dio.patch('/v1/sessions/$id', data: {...query, 'status': 'ended'});
  }

  Future<void> delete(String id) async {
    await _dio.delete('/v1/sessions/$id', queryParameters: query);
  }

  Future<String> ask(Session s, String intent) async {
    return _ask({
      ...query,
      'session_id': s.id,
      'intent': intent,
      'consent': true,
    });
  }

  Future<String> askContext({
    Session? session,
    required String intent,
    String? question,
  }) => _ask({
    ...query,
    'context': session == null ? 'live' : 'session',
    if (session != null) 'session_id': session.id,
    'intent': intent,
    'question': ?question,
    'consent': true,
  });

  Future<String> _ask(Json body) async {
    final result = await _dio.post(
      '/v1/assistant',
      data: body,
      options: Options(receiveTimeout: const Duration(seconds: 35)),
    );
    final text = result.data['answer'];
    if (text is! String || text.trim().isEmpty) throw const FormatException();
    return text;
  }

  void close() => _dio.close(force: true);
}
