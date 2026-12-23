import 'dart:math' as math;

typedef Json = Map<String, dynamic>;

enum LinkState { connecting, connected, offline }

enum Scenario {
  normal('Aktif normal'),
  alert('Pola terdeteksi'),
  recovery('Pemulihan'),
  lost('Tanpa kontak'),
  uncertain('Hasil meragukan'),
  silence('Jeda data');

  final String title;
  const Scenario(this.title);
}

enum Mood {
  waiting(
    'Menunggu data',
    'Hasil akan muncul setelah perangkat mengirim data.',
  ),
  disconnected(
    'Koneksi terputus',
    'Kami mencoba menghubungkan ulang secara otomatis.',
  ),
  stale(
    'Data tertunda',
    'Belum ada pembacaan baru selama lebih dari 10 detik.',
  ),
  contact(
    'Tempelkan jari',
    'Letakkan ujung jari di atas sensor, lalu jaga agar tetap diam.',
  ),
  warm(
    'Kalibrasi sensor',
    'Pertahankan posisi jari. Perangkat sedang mengumpulkan data awal.',
  ),
  normal('Pemantauan aktif', 'Perangkat membaca pola aktif normal.'),
  pending('Memeriksa pola', 'Perangkat sedang memeriksa perubahan sinyal.'),
  confirmed(
    'Panduan tersedia',
    'Perangkat mengenali perubahan pola. Mau mencoba panduan napas?',
  ),
  uncertain(
    'Masih memantau',
    'Hasil sementara belum meyakinkan. Pengukuran berlanjut.',
  ),
  recovery('Fase pemulihan', 'Model mengenali pola pemulihan.'),
  unknown('Belum ada hasil', 'Status atau prediksi belum dikenali.'),
  signal('Sinyal belum lengkap', 'Periksa kembali posisi jari pada sensor.');

  final String title, hint;
  const Mood(this.title, this.hint);
}

const handlers = {
  'NORMAL',
  'NO_CONTACT',
  'WARMING_UP',
  'PENDING_PANIC',
  'CONFIRMED_PANIC',
  'DOUBTFUL_PANIC',
};
const labels = {'Normal_Active', 'Acute_Panic', 'Recovery'};
String origin(String? raw) => switch (raw) {
  'hardware' => 'hardware',
  'simulation' => 'simulation',
  _ => 'unknown',
};
String two(int n) => n.toString().padLeft(2, '0');
String clock(DateTime t) {
  final d = t.toLocal();
  return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}

String dateLabel(DateTime t) {
  final d = t.toLocal();
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

String durationLabel(Duration d) {
  final seconds = math.max(d.inSeconds, 0);
  return '${seconds >= 3600 ? "${two(seconds ~/ 3600)}:" : ""}${two((seconds ~/ 60) % 60)}:${two(seconds % 60)}';
}

bool validId(String id) =>
    RegExp(r'^[A-Za-z0-9_][a-zA-Z0-9_.-]{0,95}$').hasMatch(id);

class Settings {
  final bool simulation, alerts;
  final String url, device, token, theme;
  const Settings({
    this.simulation = true,
    this.alerts = false,
    this.url = '',
    this.device = 'aura-001',
    this.token = '',
    this.theme = 'dark',
  });
  Json toJson() => {
    'local': simulation,
    'alerts': alerts,
    'url': url,
    'device': device,
    'token': token,
    'theme': theme,
  };
  factory Settings.fromJson(Json j) => Settings(
    simulation: j['local'] != false,
    alerts: j['alerts'] == true,
    url: j['url'] ?? '',
    device: j['device'] ?? 'aura-001',
    token: j['token'] ?? '',
    theme: j['theme'] ?? 'dark',
  );
  Settings copy({
    bool? simulation,
    bool? alerts,
    String? url,
    String? device,
    String? token,
    String? theme,
  }) => Settings(
    simulation: simulation ?? this.simulation,
    alerts: alerts ?? this.alerts,
    url: url ?? this.url,
    device: device ?? this.device,
    token: token ?? this.token,
    theme: theme ?? this.theme,
  );
}

class Reading {
  final DateTime at;
  final String device, source, handler;
  final String model;
  final String? prediction;
  final double bpm, spo2, humidity;
  final double? confidence, temp;
  final bool contact;
  const Reading({
    required this.at,
    required this.device,
    required this.source,
    required this.handler,
    required this.prediction,
    required this.bpm,
    required this.spo2,
    required this.humidity,
    required this.confidence,
    required this.temp,
    required this.contact,
    this.model = 'demo',
  });
  static Reading? parse(
    Object? raw, {
    DateTime? now,
    bool requireTime = false,
  }) {
    if (raw is! Json || raw['retained'] == true || raw['retain'] == true) {
      return null;
    }
    double? number(Object? x) => x is num && x.isFinite ? x.toDouble() : null;
    final b = number(raw['bpm']),
        s = number(raw['spo2']),
        h = number(raw['breath_hum']);
    final c = raw.containsKey('finger_contact')
        ? raw['finger_contact']
        : raw['wristband_worn'];
    if (raw.containsKey('finger_contact') &&
        raw.containsKey('wristband_worn') &&
        raw['finger_contact'] != raw['wristband_worn']) {
      return null;
    }
    if (b == null ||
        b < 0 ||
        s == null ||
        s < 0 ||
        s > 100 ||
        h == null ||
        h < 0 ||
        h > 100 ||
        c is! bool) {
      return null;
    }
    final time = raw['received_at'];
    final parsed = time is String ? DateTime.tryParse(time) : null;
    if ((requireTime || time != null) && (parsed == null || !parsed.isUtc)) {
      return null;
    }
    final a = number(raw['ai_confidence']);
    final id = raw['device_id'];
    if (id != null && (id is! String || !validId(id))) return null;
    final source = origin(
      raw['data_source'] is String ? raw['data_source'] : null,
    );
    return Reading(
      at: parsed ?? (now ?? DateTime.now()).toUtc(),
      device: id ?? '',
      source: source,
      model: source == 'hardware' && raw['model_status'] == 'real'
          ? 'real'
          : 'demo',
      handler: handlers.contains(raw['handler_status'])
          ? raw['handler_status']
          : 'UNKNOWN',
      prediction: labels.contains(raw['ai_prediction'])
          ? raw['ai_prediction']
          : null,
      bpm: b,
      spo2: s,
      humidity: h,
      confidence: a != null && a >= 0 && a <= 1 ? a : null,
      temp: number(raw['bme_temp'] ?? raw['room_temp']),
      contact: c,
    );
  }

  bool get hasContact => contact && handler != 'NO_CONTACT';
  bool get validBiometrics => hasContact && bpm > 0 && spo2 > 0;
  // Firmware has no BME validity flag. A zero humidity/temperature pair
  // may be the firmware's sentinel for an unsuccessful BME read.
  bool get humidityAvailable =>
      source != 'hardware' || humidity != 0 || (temp != null && temp != 0);
  bool get canPredict =>
      validBiometrics && handler != 'WARMING_UP' && humidityAvailable;
  double? value(int index) => switch (index) {
    0 => hasContact && bpm > 0 ? bpm : null,
    1 => hasContact && spo2 > 0 ? spo2 : null,
    _ => humidityAvailable ? humidity : null,
  };
  Mood get mood {
    if (!hasContact) return Mood.contact;
    if (handler == 'WARMING_UP') return Mood.warm;
    if (!canPredict) return Mood.signal;
    return switch (handler) {
      'PENDING_PANIC' => Mood.pending,
      'DOUBTFUL_PANIC' => Mood.uncertain,
      'CONFIRMED_PANIC' => Mood.confirmed,
      'NORMAL' => switch (prediction) {
        'Normal_Active' => Mood.normal,
        'Recovery' => Mood.recovery,
        _ => Mood.unknown,
      },
      _ => Mood.unknown,
    };
  }

  Json toJson() => {
    'received_at': at.toUtc().toIso8601String(),
    'device_id': device,
    'data_source': source,
    'handler_status': handler,
    'finger_contact': contact,
    'bpm': bpm,
    'spo2': spo2,
    'breath_hum': humidity,
    'bme_temp': temp,
    'ai_prediction': prediction,
    'ai_confidence': confidence,
    'model_status': model,
  };
}

class Demo {
  int counter = 0;
  Scenario scenario;
  Demo([this.scenario = Scenario.normal]);
  Reading? next(DateTime t) {
    if (scenario == Scenario.silence) return null;
    final i = ++counter, lost = scenario == Scenario.lost;
    final warm = i <= 3 && !lost;
    final active = scenario == Scenario.alert || scenario == Scenario.uncertain;
    final recovery = scenario == Scenario.recovery;
    final status = lost
        ? 'NO_CONTACT'
        : warm
        ? 'WARMING_UP'
        : !active
        ? 'NORMAL'
        : i <= 13
        ? 'PENDING_PANIC'
        : scenario == Scenario.alert
        ? 'CONFIRMED_PANIC'
        : 'DOUBTFUL_PANIC';
    double round(double n) => (n * 10).round() / 10;
    return Reading(
      at: t.toUtc(),
      device: 'sim-001',
      source: 'simulation',
      handler: status,
      prediction: lost || warm
          ? null
          : active
          ? 'Acute_Panic'
          : recovery
          ? 'Recovery'
          : 'Normal_Active',
      bpm: lost
          ? 0
          : round(
              (scenario == Scenario.alert
                      ? 108
                      : recovery
                      ? 90
                      : 76) +
                  3 * math.sin(i / 4) +
                  2 * math.sin(i * 3.7),
            ),
      spo2: lost ? 0 : round(97.5 + math.sin(i * .5) * .8),
      humidity: round(65 + (active ? 8 : 3) * math.sin(i * 1.7)),
      confidence: null,
      temp: 30.5,
      contact: !lost,
    );
  }
}

class Session {
  final String id, device, source, model;
  final DateTime start;
  final DateTime? end;
  final List<Reading> readings;
  final int? total;
  final bool cached;
  Session({
    required this.id,
    required this.device,
    required this.source,
    required this.model,
    required this.start,
    this.end,
    this.total,
    this.cached = false,
    List<Reading>? readings,
  }) : readings = readings ?? [];
  int get count => total ?? readings.length;
  bool get hasCompleteReadings => readings.length == count;
  Session copy({bool? cached, bool summary = false}) => Session(
    id: id,
    device: device,
    source: source,
    model: model,
    start: start,
    end: end,
    total: count,
    readings: summary ? [] : readings,
    cached: cached ?? this.cached,
  );
  bool sameVersion(Session other) =>
      id == other.id &&
      device == other.device &&
      source == other.source &&
      model == other.model &&
      start == other.start &&
      end == other.end &&
      count == other.count;
  Session finish(DateTime t) => Session(
    id: id,
    device: device,
    source: source,
    model: model,
    start: start,
    end: t,
    readings: readings,
  );
  factory Session.fromJson(Json j, {bool detail = false}) {
    final id = j['session_id'], device = j['device_id'];
    if (id is! String ||
        !validId(id) ||
        device is! String ||
        !validId(device)) {
      throw const FormatException();
    }
    final start = DateTime.parse(j['started_at']),
        stop = j['ended_at'] == null ? null : DateTime.parse(j['ended_at']);
    if (!start.isUtc ||
        (stop != null && (!stop.isUtc || stop.isBefore(start)))) {
      throw const FormatException();
    }
    final source = origin(j['source'] ?? j['data_source']);
    final rows = <Reading>[];
    if (detail && j['readings'] is! List) throw const FormatException();
    for (final item in j['readings'] ?? []) {
      final row = Reading.parse(item, requireTime: true);
      if (row == null ||
          row.source != source ||
          (row.device.isNotEmpty && row.device != device)) {
        throw const FormatException();
      }
      rows.add(row);
    }
    rows.sort((a, b) => a.at.compareTo(b.at));
    final n = j['reading_count'];
    if (n != null && (n is! int || n < 0 || (detail && n != rows.length))) {
      throw const FormatException();
    }
    return Session(
      id: id,
      device: device,
      source: source,
      model: source == 'hardware' && j['model_status'] == 'real'
          ? 'real'
          : 'demo',
      start: start,
      end: stop,
      total: n,
      readings: rows,
    );
  }
  Json toJson() => {
    'session_id': id,
    'device_id': device,
    'source': source,
    'model_status': model,
    'started_at': start.toUtc().toIso8601String(),
    'ended_at': end?.toUtc().toIso8601String(),
    'reading_count': count,
    'readings': readings.map((e) => e.toJson()).toList(),
  };
  String csv() {
    final out = StringBuffer(
      'session_id,received_at,device_id,data_source,handler_status,finger_contact,bpm,spo2,breath_hum,bme_temp,ai_prediction,ai_confidence,model_status\r\n',
    );
    for (final r in readings) {
      // All string values are strict identifiers, enum values or ISO timestamps.
      out.write('$id,${r.toJson().values.map((v) => v ?? "").join(",")}\r\n');
    }
    return out.toString();
  }
}

const breathCycleSeconds = 10;

({String label, int left, double progress}) breathPhase(Duration elapsed) {
  final x = elapsed.inMilliseconds % (breathCycleSeconds * 1000);
  if (x < 4000) {
    return (label: 'Tarik napas', left: 4 - x ~/ 1000, progress: x / 4000);
  }
  return (
    label: 'Embuskan',
    left: breathCycleSeconds - x ~/ 1000,
    progress: (breathCycleSeconds * 1000 - x) / 6000,
  );
}
