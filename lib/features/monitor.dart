import '../core/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:go_router/go_router.dart';
import '../core/controller.dart';
import '../core/design.dart';
import '../data/models.dart';

String metric(double? value, int i) =>
    value?.toStringAsFixed(i == 0 ? 0 : 1) ?? '—';

class TelemetryChart extends StatelessWidget {
  final List<Reading> rows;
  final int index;
  final bool summary, fresh;
  const TelemetryChart(
    this.rows,
    this.index, {
    super.key,
    this.summary = false,
    this.fresh = true,
  });
  @override
  Widget build(BuildContext context) {
    final ink = context.tone(index);
    final start = rows.firstOrNull?.at;
    final n = rows.length;
    final seconds = n > 1
        ? rows.last.at.difference(start!).inMilliseconds / 1000
        : 1.0;
    final data = <FlSpot>[];
    int samples = 0;
    double low = double.infinity, high = double.negativeInfinity, sum = 0;
    DateTime? prev;
    for (final r in rows) {
      final v = r.value(index);
      final gap =
          prev != null && r.at.difference(prev) > const Duration(seconds: 10);
      prev = r.at;
      if ((v == null || gap) && data.isNotEmpty && !data.last.isNull()) {
        data.add(FlSpot.nullSpot);
      }
      if (v == null) continue;
      final x = r.at.difference(start!).inMilliseconds / 1000;
      data.add(FlSpot(x, v));
      samples++;
      sum += v;
      if (v < low) low = v;
      if (v > high) high = v;
    }
    if (data.isNotEmpty && data.last.isNull()) data.removeLast();
    final minY = samples == 0
        ? 0.0
        : (low - (index == 1 ? 1 : 3)).clamp(0, double.infinity).toDouble();
    final maxY = samples == 0 ? 1.0 : (high + (index == 1 ? 1 : 3));
    final value = summary
        ? (samples == 0 ? null : sum / samples)
        : fresh
        ? rows.lastOrNull?.value(index)
        : null;
    return Panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icons[index], color: ink, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  names[index],
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          smallGap,
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              Text(
                metric(value, index),
                style: heading.copyWith(fontSize: 25, color: ink),
              ),
              Note(units[index]),
              if (summary) const Note('rata-rata'),
            ],
          ),
          gap,
          SizedBox(
            height: 94,
            child: samples == 0
                ? const Center(child: Note('Belum ada sinyal valid'))
                : LineChart(
                    LineChartData(
                      minX: 0,
                      maxX: seconds <= 0 ? 1 : seconds,
                      minY: minY,
                      maxY: maxY,
                      borderData: FlBorderData(show: false),
                      titlesData: const FlTitlesData(show: false),
                      lineTouchData: const LineTouchData(enabled: false),
                      gridData: FlGridData(
                        drawVerticalLine: false,
                        horizontalInterval: (maxY - minY) / 3,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: context.colors.outlineVariant,
                          strokeWidth: .75,
                          dashArray: [5, 5],
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: data,
                          isCurved: false,
                          color: ink,
                          barWidth: 2.1,
                          isStrokeCapRound: true,
                          dotData: FlDotData(
                            show: samples < 4,
                            getDotPainter: (a, b, c, d) => FlDotCirclePainter(
                              radius: 2,
                              color: ink,
                              strokeWidth: 0,
                            ),
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                ink.withValues(alpha: .22),
                                ink.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    duration: Duration.zero,
                  ),
          ),
          if (n > 0) ...[
            smallGap,
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 15,
              children: [Note(clock(rows.first.at)), Note(clock(rows.last.at))],
            ),
          ],
          if (samples > 0) ...[
            smallGap,
            Note(
              'Min ${metric(low, index)}     Maks ${metric(high, index)}     $samples valid',
            ),
          ],
        ],
      ),
    );
  }
}

class ScenarioPicker extends StatelessWidget {
  final AuraController c;
  const ScenarioPicker(this.c, {super.key});
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<Scenario>(
    key: ValueKey(c.demo.scenario),
    initialValue: c.demo.scenario,
    decoration: const InputDecoration(
      labelText: 'Skenario simulasi',
      prefixIcon: Icon(Icons.science_outlined),
    ),
    isExpanded: true,
    items: [
      for (final s in Scenario.values)
        DropdownMenuItem(value: s, child: Text(s.title)),
    ],
    onChanged: (s) {
      if (s != null) c.select(s);
    },
  );
}

class SessionButton extends StatelessWidget {
  final AuraController c;
  const SessionButton(this.c, {super.key});
  @override
  Widget build(BuildContext context) {
    final running = c.active != null;
    final blocked =
        c.busy ||
        c.loadingHistory ||
        (!running &&
            (!c.fresh ||
                c.last?.source == 'unknown' ||
                c.historyError != null));
    return FilledButton.icon(
      onPressed: blocked
          ? null
          : () async {
              final navigation = GoRouter.of(context);
              await guard(context, () async {
                await c.toggleSession();
                if (!context.mounted) return;
                if (running) {
                  navigation.go('/insights');
                } else {
                  toast(context, 'Sesi dimulai. Data baru akan tercatat.');
                }
              });
            },
      icon: Icon(
        running
            ? Icons.stop_circle_outlined
            : Icons.fiber_manual_record_outlined,
      ),
      label: Text(
        c.busy
            ? 'Memproses…'
            : running
            ? 'Akhiri sesi'
            : 'Mulai sesi',
      ),
    );
  }
}

class Monitor extends ConsumerStatefulWidget {
  const Monitor({super.key});
  @override
  ConsumerState<Monitor> createState() => _MonitorState();
}

class _MonitorState extends ConsumerState<Monitor> {
  int window = 60;
  @override
  Widget build(BuildContext context) {
    final c = ref.watch(auraProvider);
    final last = c.last;
    final readings = c.live
        .where((r) => c.now().difference(r.at) < Duration(seconds: window))
        .toList();
    final valid = c.fresh && last != null;
    final show = valid && last.canPredict;
    return ListView(
      padding: pagePad,
      children: [
        const Text('Monitor', style: title),
        smallGap,
        Note(c.mood.title, color: context.tint(c.mood)),
        gap,
        if (c.config.simulation) ...[ScenarioPicker(c), gap],
        if (c.mood == Mood.confirmed) ...[
          FilledButton.tonalIcon(
            onPressed: () => context.go('/rebalance'),
            icon: const Icon(Icons.air),
            label: const Text('Buka Rebalance'),
          ),
          smallGap,
        ],
        if (c.active != null) ...[
          Note(
            'Sesi berjalan   ${durationLabel(c.now().difference(c.active!.start))}',
            center: true,
          ),
          smallGap,
        ],
        SessionButton(c),
        smallGap,
        if (c.historyError != null)
          TextButton(
            onPressed: c.reload,
            child: const Text('Muat ulang status sesi'),
          ),
        if (c.active != null)
          TextButton.icon(
            icon: const Icon(Icons.download_outlined),
            label: const Text('Ekspor sesi berjalan'),
            onPressed: () => guard(context, () async {
              final s = await c.detail(c.active!);
              if (s.count == 0) {
                if (context.mounted) {
                  toast(context, 'Belum ada pembacaan pada sesi ini.');
                }
                return;
              }
              final saved = await c.vault.export(s);
              if (saved && context.mounted) toast(context, 'CSV tersimpan.');
            }),
          ),
        gap,
        Panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Pair(
                'Perangkat',
                c.config.simulation ? 'sim-001' : c.config.device,
              ),
              Pair(
                'Kontak jari',
                valid ? (last.hasContact ? 'Ya' : 'Tidak') : '—',
              ),
              Pair(
                'Kualitas PPG',
                valid
                    ? (last.validBiometrics ? 'Sinyal tersedia' : 'Tidak valid')
                    : '—',
              ),
              Pair(
                'Kelembapan BME280',
                valid
                    ? (last.humidityAvailable
                          ? 'Pembacaan tersedia'
                          : 'Belum dapat dipastikan')
                    : '—',
              ),
              Pair('Prediksi model', show ? last.prediction ?? '—' : '—'),
              Pair(
                'Confidence',
                show && last.prediction != null && last.confidence != null
                    ? '${(last.confidence! * 100).toStringAsFixed(1)}%'
                    : '—',
              ),
              Pair(
                valid ? 'Handler' : 'Handler terakhir',
                last?.handler ?? '—',
              ),
              if (c.confirmedUncertain) ...[
                smallGap,
                const Note(
                  'Status terakhir terkonfirmasi. Sinyal tidak lengkap atau data tertunda; status motor belum dapat dipastikan.',
                ),
              ],
              Pair('Pesan ditolak', '${c.rejected}'),
              if (last != null) Pair('Terakhir', clock(last.at)),
              if (!c.config.simulation)
                Pair(
                  'Broker MQTT',
                  c.broker == null
                      ? 'Belum diketahui'
                      : c.broker!
                      ? 'Tersambung'
                      : 'Terputus',
                ),
              if (c.fault != null) Note(c.fault!),
            ],
          ),
        ),
        gap,
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 60, label: Text('1 mnt')),
            ButtonSegment(value: 300, label: Text('5 mnt')),
            ButtonSegment(value: 600, label: Text('10 mnt')),
          ],
          selected: {window},
          onSelectionChanged: (s) => setState(() => window = s.single),
        ),
        gap,
        for (int i = 0; i < 3; i++) ...[
          TelemetryChart(readings, i, fresh: c.fresh),
          gap,
        ],
        const Note(
          'Bagian grafik yang terputus menandai sinyal yang hilang. Kelembapan napas dinyatakan dalam persen.',
        ),
      ],
    );
  }
}
