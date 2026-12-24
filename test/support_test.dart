import 'package:aura_sense/core/controller.dart';
import 'package:aura_sense/core/material.dart';
import 'package:aura_sense/data/gateway.dart';
import 'package:aura_sense/data/models.dart';
import 'package:aura_sense/features/support.dart';
import 'package:aura_sense/features/trusted_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'test_vault.dart';

const scope = Settings(
  simulation: false,
  url: 'https://example.invalid',
  device: 'esp32-demo',
);

class SupportVault extends TestVault {
  int captures = 0;

  @override
  Future<Json?> supportLocation() async {
    captures++;
    return null;
  }

  @override
  Future<void> writeSupportPhone(Settings scope, Json? contact) async {}
}

class SupportApi extends Api {
  SupportApi({this.manual = true}) : super(scope);

  final bool manual;
  final requests = <Json>[];
  Json? episode;
  int? duration;

  @override
  Future<WebSocketChannel> supportEvents() async =>
      throw const FormatException();

  @override
  Future<Json> support(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, dynamic> parameters = const {},
  }) async {
    if (method != 'GET') {
      requests.add({'path': path, ...?body});
    }
    if (path == 'escalation/settings' && method == 'PATCH') {
      duration = body?['panic_duration_minutes'] as int?;
    }
    return switch (path) {
      'escalation/settings' => {
        'telegram_ready': true,
        'manual_available': manual,
        'location_enabled': true,
        'panic_duration_minutes': duration,
        'alert_after_s': (duration ?? 1) * 60,
        'fixture_available': !manual,
      },
      'trusted-contacts' => {
        'items': [
          {
            'id': 'contact-1',
            'display_name': 'Mitra Demo',
            'is_primary': true,
            'status': 'verified',
          },
        ],
      },
      'alerts' || 'trusted-contacts/contact-1/test' => receipt('queued'),
      'alerts/demo-alert' => receipt('acknowledged'),
      'episodes/active' => {'episode': episode},
      'episodes/demo-episode/check-in' => {
        ...?episode,
        'test_armed': body?['test_confirmed'] == true,
      },
      _ => {},
    };
  }

  Json receipt(String state) => {
    'alert_id': 'demo-alert',
    'state': state,
    'reason': 'manual',
    'source': 'hardware',
    'created_at': '2026-12-24T07:00:00Z',
    'deliveries': <Json>[
      {
        'contact_name': 'Mitra Demo',
        'part': 'message',
        'state': state,
        'attempt_count': 1,
      },
    ],
  };
}

void main() {
  testWidgets('Manual SOS confirms recipient and survives missing location', (
    t,
  ) async {
    final vault = SupportVault();
    final api = SupportApi();
    final controller = AuraController(vault)..api = api;
    await t.pumpWidget(
      ProviderScope(
        overrides: [auraProvider.overrideWith((_) => controller)],
        child: const MaterialApp(home: Scaffold(body: SupportButton())),
      ),
    );
    await t.tap(find.text('Minta bantuan'));
    await t.pumpAndSettle();
    expect(find.text('Penerima Telegram • Mitra Demo'), findsOneWidget);
    await t.tap(find.text('Batal'));
    await t.pumpAndSettle();
    expect(api.requests, isEmpty);
    expect(vault.captures, 0);
    await t.tap(find.text('Minta bantuan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sertakan lokasi sekali ini'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Kirim SOS sekarang'));
    await t.pumpAndSettle();
    expect(vault.captures, 1);
    final request = api.requests.single;
    expect(request['path'], 'alerts');
    expect(request['confirmed'], true);
    expect(request['include_location'], true);
    expect(request['location'], isNull);
    expect(request['contact_ids'], ['contact-1']);
    expect(find.text('Kontak mengonfirmasi bantuan').first, findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Demo help requires confirmation and sends only TEST', (t) async {
    final api = SupportApi(manual: false);
    final controller = AuraController(SupportVault())..api = api;
    await t.pumpWidget(
      ProviderScope(
        overrides: [auraProvider.overrideWith((_) => controller)],
        child: const MaterialApp(home: Scaffold(body: SupportButton())),
      ),
    );
    await t.tap(find.text('Minta bantuan'));
    await t.pumpAndSettle();
    expect(find.text('Kirim pesan TEST?'), findsOneWidget);
    expect(api.requests, isEmpty);
    await t.tap(find.widgetWithText(FilledButton, 'Kirim TEST'));
    await t.pumpAndSettle();
    expect(api.requests.single['path'], 'trusted-contacts/contact-1/test');
    expect(api.requests.single['confirmed'], true);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('User can set the panic duration in minutes', (t) async {
    final api = SupportApi(manual: false);
    final controller = AuraController(SupportVault())..api = api;
    addTearDown(controller.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: TrustedContacts(controller: controller, api: api),
      ),
    );
    await t.pumpAndSettle();
    final duration = find.text('Durasi panik untuk eskalasi');
    await t.ensureVisible(duration);
    await t.tap(duration);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '31');
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(api.requests, isEmpty);
    await t.enterText(find.byType(TextFormField), '3');
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(api.requests.single['panic_duration_minutes'], 3);
    expect(find.text('3 menit berturut-turut'), findsOneWidget);
  });

  testWidgets('TEST requires an explicit button and fixture is labeled', (
    t,
  ) async {
    final vault = SupportVault();
    final api = SupportApi(manual: false);
    final controller = AuraController(vault)..api = api;
    api.episode = {
      'id': 'demo-episode',
      'source': 'simulation',
      'checkin_state': 'pending',
      'server_time': '2026-12-24T07:00:00Z',
      'checkin_deadline': '2026-12-24T07:00:15Z',
    };
    addTearDown(controller.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CheckInBanner(controller: controller, api: api),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Check-in SIMULASI'), findsOneWidget);
    expect(api.requests.single['decision'], 'presented');
    await t.tap(find.text('Izinkan TEST Telegram'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kembali'));
    await t.pumpAndSettle();
    expect(
      api.requests.where((request) => request['decision'] == 'arm_test'),
      isEmpty,
    );
    await t.tap(find.text('Izinkan TEST Telegram'));
    await t.pumpAndSettle();
    await t.tap(find.text('Izinkan satu TEST'));
    await t.pumpAndSettle();
    expect(api.requests.last['decision'], 'arm_test');
    expect(api.requests.last['test_confirmed'], true);
    expect(
      api.requests.where((request) => request['path'] == 'alerts'),
      isEmpty,
    );
    await t.pumpWidget(const SizedBox());
  });
}
