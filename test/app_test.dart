import 'dart:io';
import 'dart:ui' as ui;
import 'package:aura_sense/core/material.dart';
import 'package:aura_sense/core/controller.dart';
import 'package:aura_sense/data/models.dart';
import 'package:aura_sense/main.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'Plus Jakarta Sans',
    )..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  testWidgets(
    'First launch, simulation, live charts, history, breathing and settings',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final v = TestVault();
      final baseTime = t.binding.clock.now();
      final c = AuraController(
        v,
        clock: () => DateTime.utc(
          2026,
          12,
          23,
          2,
          10,
        ).add(t.binding.clock.now().difference(baseTime)),
      );
      final frame = GlobalKey();
      Future<void> picture(String name) async {
        const path = String.fromEnvironment('CAPTURE');
        if (path.isEmpty) return;
        await t.pump();
        await t.runAsync(() async {
          final img =
              await (frame.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$path/$name.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          img.dispose();
        });
      }

      Future<void> tap(String text) async {
        final f = find.text(text).last;
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
        await t.pump();
        await t.pump(const Duration(milliseconds: 470));
        await t.pump();
      }

      await t.pumpWidget(
        ProviderScope(
          overrides: [auraProvider.overrideWith((ref) => c..init())],
          child: RepaintBoundary(key: frame, child: const AuraApp()),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await picture('01-onboarding');
      await tap('Mulai simulasi');
      await t.pump(const Duration(seconds: 5));
      expect(find.text('Pemantauan aktif'), findsOneWidget);
      await picture('02-home');
      await tap('Monitor');
      await tap('Mulai sesi');
      await t.pump(const Duration(seconds: 20));
      expect(c.active!.count, greaterThanOrEqualTo(20));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(seconds: 5));
      await t.pump(const Duration(milliseconds: 400));
      await picture('03-monitor');
      c.select(Scenario.alert);
      await t.pump(const Duration(seconds: 14));
      expect(find.text('Buka Rebalance'), findsOneWidget);
      await tap('Akhiri sesi');
      expect(c.history.length, 1);
      expect(find.text('Riwayat simulasi di HP ini.'), findsOneWidget);
      await picture('04-insights');
      await tap(clock(c.history.first.start));
      await t.pump();
      expect(find.text('Detail sesi'), findsOneWidget);
      await picture('05-detail');
      await t.pageBack();
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await tap('Rebalance');
      await tap('Mulai panduan');
      await t.pump(const Duration(milliseconds: 2300));
      await picture('06-rebalance');
      await tap('Jeda');
      expect(find.text('Lanjutkan'), findsOneWidget);
      await tap('Berhenti');
      expect(find.text('Mulai panduan'), findsOneWidget);
      await tap('Home');
      await t.tap(find.byTooltip('Pengaturan'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await tap('Terang');
      await tap('Simpan pengaturan');
      await t.pump(const Duration(milliseconds: 500));
      expect(c.config.theme, 'light');
      await picture('07-light');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );

  testWidgets('Compact display, larger text and missing signal', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final vault = TestVault()..settings = const Settings();
    final c = AuraController(vault, clock: () => t.binding.clock.now());
    await t.pumpWidget(
      ProviderScope(
        overrides: [auraProvider.overrideWith((ref) => c..init())],
        child: const AuraApp(),
      ),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 5));
    expect(find.text('Pemantauan aktif'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Monitor'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    c.select(Scenario.lost);
    await t.pump(const Duration(seconds: 3));
    expect(c.mood, Mood.contact);
    c.select(Scenario.silence);
    await t.pump(const Duration(seconds: 11));
    expect(c.fresh, false);
    expect(find.text('Data tertunda'), findsWidgets);
    expect(t.takeException(), isNull);
    for (final label in ['Insights', 'Rebalance', 'Home']) {
      await t.tap(find.text(label).last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });
}
