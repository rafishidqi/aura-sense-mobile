import 'package:aura_sense/core/controller.dart';
import 'package:aura_sense/core/material.dart';
import 'package:aura_sense/data/gateway.dart';
import 'package:aura_sense/data/models.dart';
import 'package:aura_sense/features/insights.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_vault.dart';

class AssistantFixture extends Api {
  final requests = <String>[];
  final Session data;
  AssistantFixture(this.data, super.config);
  @override
  Future<Session> detail(String id) async => data;
  @override
  Future<String> ask(Session s, String intent) async {
    requests.add(intent);
    if (intent == 'grounding') throw const FormatException();
    return 'Ada satu pembacaan simulasi.';
  }
}

void main() {
  testWidgets('Consent per assistant request, cancel and failure', (t) async {
    final now = DateTime.utc(2026, 12, 23);
    final session = Session(
      id: 'demo-1',
      device: 'sim-001',
      source: 'simulation',
      model: 'demo',
      start: now,
      end: now.add(const Duration(seconds: 1)),
      readings: [Demo().next(now)!],
    );
    const cfg = Settings(
      simulation: false,
      url: 'https://example.invalid',
      device: 'sim-001',
    );
    final api = AssistantFixture(session, cfg);
    final c = AuraController(TestVault())
      ..config = cfg
      ..api = api;
    await t.pumpWidget(
      ProviderScope(
        overrides: [auraProvider.overrideWith((ref) => c)],
        child: MaterialApp(home: Detail(session)),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Ringkasan sesi'),
      370,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    Future<void> tap(String label) async {
      final item = find.text(label).last;
      await t.ensureVisible(item);
      await t.pumpAndSettle();
      await t.tap(item);
      await t.pumpAndSettle();
    }

    await tap('Ringkasan sesi');
    expect(api.requests, isEmpty);
    await tap('Batal');
    expect(api.requests, isEmpty);
    await tap('Ringkasan sesi');
    await tap('Setuju dan kirim');
    expect(api.requests, ['summary']);
    expect(find.text('Ada satu pembacaan simulasi.'), findsOneWidget);
    await tap('Panduan grounding');
    expect(api.requests, ['summary']);
    await tap('Setuju dan kirim');
    expect(api.requests, ['summary', 'grounding']);
    expect(
      find.text('Format data server tidak sesuai kontrak.'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
