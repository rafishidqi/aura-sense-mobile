import 'core/material.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'core/controller.dart';
import 'core/design.dart';
import 'features/settings.dart';
import 'features/home.dart';
import 'features/monitor.dart';
import 'features/rebalance.dart';
import 'features/insights.dart';
import 'features/assistant.dart';
import 'features/support.dart';
import 'data/models.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Plus Jakarta Sans',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  runApp(const ProviderScope(child: AuraApp()));
}

const paths = ['/', '/monitor', '/rebalance', '/insights'];

class AuraApp extends ConsumerStatefulWidget {
  const AuraApp({super.key});
  @override
  ConsumerState<AuraApp> createState() => _AuraAppState();
}

class _AuraAppState extends ConsumerState<AuraApp> {
  late final router = GoRouter(
    routes: [
      for (var i = 0; i < paths.length; i++)
        GoRoute(
          path: paths[i],
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: Shell(index: paths.indexOf(state.uri.path)),
          ),
        ),
    ],
  );
  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(auraProvider.select((a) => a.config.theme));
    return MaterialApp.router(
      title: 'AURA-Sense',
      debugShowCheckedModeBanner: false,
      theme: auraTheme(false),
      darkTheme: auraTheme(true),
      themeMode: switch (theme) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      },
      routerConfig: router,
    );
  }
}

class Shell extends ConsumerWidget {
  final int index;
  const Shell({super.key, required this.index});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(auraProvider);
    if (!c.ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!c.setup) return const Setup(first: true);
    const views = [Home(), Monitor(), Rebalance(), Insights()];
    final info = c.stale
        ? 'Data tertunda'
        : c.link == LinkState.offline || c.broker == false
        ? 'Terputus'
        : c.link == LinkState.connecting
        ? 'Menyambung…'
        : c.fresh
        ? 'Terkini'
        : 'Menunggu';
    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && index != 0) context.go('/');
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('AURA-Sense'),
          actions: [
            IconButton(
              tooltip: 'Asisten Gemini',
              onPressed: () => assistantPage(context),
              icon: const Icon(Icons.auto_awesome_outlined),
            ),
            IconButton(
              tooltip: 'Pengaturan',
              onPressed: () => settingsPage(context),
              icon: const Icon(Icons.tune_rounded),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 7,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Flag(
                            c.label,
                            color: c.simulated
                                ? context.tone(2)
                                : context.colors.primary,
                          ),
                          Flag(
                            c.model == 'demo'
                                ? 'MODEL DEMO'
                                : 'MODEL TERVERIFIKASI',
                            color: context.colors.onSurfaceVariant,
                          ),
                          Note(info, color: context.tint(c.mood)),
                        ],
                      ),
                    ),
                  ),
                  if (c.api case final api?)
                    CheckInBanner(key: ObjectKey(api), controller: c, api: api),
                  Expanded(child: views[index]),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          height: 72,
          selectedIndex: index,
          onDestinationSelected: (i) {
            if (i != index) context.go(paths[i]);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.monitor_heart_outlined),
              selectedIcon: Icon(Icons.monitor_heart),
              label: 'Monitor',
            ),
            NavigationDestination(
              icon: Icon(Icons.air_rounded),
              label: 'Rebalance',
            ),
            NavigationDestination(
              icon: Icon(Icons.insights_rounded),
              label: 'Insights',
            ),
          ],
        ),
      ),
    );
  }
}
