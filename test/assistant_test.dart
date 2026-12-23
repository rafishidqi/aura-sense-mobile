import 'package:aura_sense/core/controller.dart';
import 'package:aura_sense/core/material.dart';
import 'package:aura_sense/data/gateway.dart';
import 'package:aura_sense/data/models.dart';
import 'package:aura_sense/features/insights.dart';
import 'package:aura_sense/features/assistant.dart';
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

  @override
  Future<String> askContext({
    Session? session,
    required String intent,
    String? question,
  }) async {
    requests.add('$intent:${session?.id ?? 'live'}:$question');
    return 'Jawaban berdasarkan ringkasan.';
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

  testWidgets(
    'Gemini question supports a server session with per-request consent',
    (t) async {
      final time = DateTime.utc(2026, 12, 23);
      final session = Session(
        id: 'rec-1',
        device: 'sim-001',
        source: 'simulation',
        model: 'demo',
        start: time,
        end: time.add(const Duration(seconds: 1)),
        readings: [Demo().next(time)!],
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
          child: MaterialApp(home: GeminiAssistant(initialSession: session)),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Bagaimana ringkasan sesi?');
      final submit = find.text('Tanya Gemini');
      await t.ensureVisible(submit);
      await t.tap(submit);
      await t.pumpAndSettle();
      expect(api.requests, isEmpty);
      await t.tap(find.text('Batal'));
      await t.pumpAndSettle();
      expect(api.requests, isEmpty);
      await t.tap(submit);
      await t.pumpAndSettle();
      await t.tap(find.text('Setuju dan kirim'));
      await t.pumpAndSettle();
      expect(api.requests, ['question:rec-1:Bagaimana ringkasan sesi?']);
      expect(find.text('Jawaban berdasarkan ringkasan.'), findsOneWidget);
    },
  );
}
