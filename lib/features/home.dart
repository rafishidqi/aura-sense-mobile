import '../core/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/controller.dart';
import '../core/design.dart';
import '../data/models.dart';
import 'monitor.dart';
import 'support.dart';

class Home extends ConsumerWidget {
  const Home({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(auraProvider);
    final mood = c.mood;
    final time = c.last?.at;
    final hint = mood == Mood.warm
        ? '${mood.hint} ${c.config.simulation ? "Simulasi sekitar 3 detik." : "Sekitar 50 detik sejak kontak stabil."}'
        : mood.hint;
    final tone = context.tint(mood);
    final wide =
        MediaQuery.textScalerOf(context).scale(14) > 18 ||
        MediaQuery.sizeOf(context).width < 340;
    Widget card(int i) => Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icons[i], color: context.tone(i), size: 21),
          smallGap,
          Note(wide ? names[i] : shorts[i]),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              metric(c.fresh ? c.last?.value(i) : null, i),
              style: heading.copyWith(fontSize: 25),
            ),
          ),
          Note(units[i]),
        ],
      ),
    );
    return ListView(
      padding: pagePad,
      children: [
        const SupportButton(),
        smallGap,
        if (c.config.simulation)
          Center(
            child: ActionChip(
              label: Text(c.demo.scenario.title),
              avatar: const Icon(Icons.tune_rounded, size: 17),
              onPressed: () => context.go('/monitor'),
            ),
          )
        else
          Center(child: Note(c.config.device)),
        Center(
          child: Orb(
            color: tone,
            size: (MediaQuery.sizeOf(context).height * .30).clamp(185, 290),
          ),
        ),
        Text(mood.title, style: title, textAlign: TextAlign.center),
        smallGap,
        Note(hint, center: true),
        if (c.confirmedUncertain) ...[
          smallGap,
          const Note(
            'Handler terakhir: CONFIRMED_PANIC. Sinyal tidak lengkap atau data tertunda; status motor belum dapat dipastikan.',
            center: true,
          ),
        ],
        if (c.fresh && c.last?.humidityAvailable == false) ...[
          smallGap,
          const Note('Pembacaan BME280 belum dapat dipastikan.', center: true),
        ],
        gap,
        if (mood == Mood.confirmed) ...[
          FilledButton.icon(
            onPressed: () => context.go('/rebalance'),
            icon: const Icon(Icons.air),
            label: const Text('Buka Rebalance'),
          ),
          gap,
        ],
        if (!c.config.simulation &&
            (c.link == LinkState.offline || c.stale || c.broker == false)) ...[
          if (c.fault != null) Note(c.fault!, center: true),
          TextButton.icon(
            onPressed: c.connect,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Hubungkan ulang'),
          ),
          gap,
        ],
        if (wide)
          for (int i = 0; i < 3; i++) ...[card(i), smallGap]
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: card(i)),
              ],
            ],
          ),
        smallGap,
        Note(
          time == null
              ? 'Menunggu pembacaan pertama'
              : '${c.fresh ? "Diperbarui" : "Terakhir diterima"} pukul ${clock(time)}',
          center: true,
        ),
        gap,
        if (mood != Mood.confirmed) ...[
          FilledButton.icon(
            onPressed: () => context.go('/rebalance'),
            icon: const Icon(Icons.air_rounded),
            label: const Text('Buka Rebalance'),
          ),
          smallGap,
        ],
        TextButton.icon(
          onPressed: () => context.go('/monitor'),
          icon: const Icon(Icons.show_chart_rounded),
          label: Text(
            c.active == null ? 'Lihat monitor' : 'Lihat sesi berjalan',
          ),
        ),
      ],
    );
  }
}
