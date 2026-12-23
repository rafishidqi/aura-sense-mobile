import 'dart:async';
import 'dart:convert';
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
      409 => 'Sesi berubah. Muat ulang riwayat.',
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

  Future<WebSocketChannel> connect() async {
    final url = Uri.parse('${_dio.options.baseUrl}/v1/telemetry/live');
    final socket = openSocket(
      url.replace(
        scheme: url.scheme == 'https' ? 'wss' : 'ws',
        queryParameters: query,
      ),
      config.token,
    );
    await socket.ready;
    return socket;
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
    final result = await _dio.post(
      '/v1/assistant',
      data: {...query, 'session_id': s.id, 'intent': intent, 'consent': true},
    );
    final text = result.data['answer'];
    if (text is! String || text.trim().isEmpty) throw const FormatException();
    return text;
  }

  void close() => _dio.close(force: true);
}
