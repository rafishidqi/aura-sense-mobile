import '../core/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/controller.dart';
import '../core/design.dart';
import '../data/models.dart';
import '../data/gateway.dart';
import 'monitor.dart';
import 'assistant.dart';
import 'alert_history.dart';

String sessionKind(Session s) => switch (s.source) {
  'simulation' => 'SIMULASI',
  'hardware' => 'ESP32',
  _ => 'SUMBER BELUM DIKENAL',
};
String elapsed(Session s) => s.end == null
    ? 'Sedang berjalan'
    : durationLabel(s.end!.difference(s.start));

class Insights extends ConsumerStatefulWidget {
  const Insights({super.key});
  @override
  ConsumerState<Insights> createState() => _InsightsState();
}

class _InsightsState extends ConsumerState<Insights> {
  String? filter;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(auraProvider).reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(auraProvider);
    final dates = c.history.map((e) => dateLabel(e.start)).toSet();
    final current = dates.contains(filter) ? filter : null;
    final shown = c.history
        .where((s) => current == null || dateLabel(s.start) == current)
        .toList();
    return RefreshIndicator(
      onRefresh: c.reload,
      child: ListView(
        padding: pagePad,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Row(
            children: [
              const Expanded(child: Text('Insights', style: title)),
              IconButton(
                onPressed: c.loadingHistory ? null : c.reload,
                tooltip: 'Muat ulang',
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          Note(
            c.config.simulation
                ? 'Riwayat simulasi di HP ini.'
                : c.historyCached
                ? 'Riwayat offline tersimpan untuk ${c.config.device}.'
                : 'Riwayat server untuk ${c.config.device}.',
          ),
          gap,
          OutlinedButton.icon(
            onPressed: () => assistantPage(context),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('Asisten Gemini'),
          ),
          if (c.api case final api?) ...[
            smallGap,
            OutlinedButton.icon(
              onPressed: () => alertHistoryPage(context, api),
              icon: const Icon(Icons.volunteer_activism_outlined),
              label: const Text('Riwayat bantuan'),
            ),
          ],
          gap,
          if (c.loadingHistory) const LinearProgressIndicator(),
          if (c.historyError != null) ...[
            Panel(
              Column(
                children: [
                  Text(c.historyError!),
                  TextButton(
                    onPressed: c.reload,
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
            gap,
          ],
          if (c.history.isEmpty && !c.loadingHistory && c.historyError == null)
            const Panel(
              Column(
                children: [
                  gap,
                  Icon(Icons.timeline_rounded, size: 44),
                  gap,
                  Text('Belum ada sesi', style: heading),
                  smallGap,
                  Note(
                    'Buka Monitor, mulai sesi, lalu akhiri untuk melihat grafik dan mengekspor CSV.',
                    center: true,
                  ),
                  gap,
                ],
              ),
            ),
          if (dates.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              key: ValueKey(current),
              initialValue: current ?? '',
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.date_range_outlined),
                labelText: 'Tanggal sesi',
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('Semua tanggal')),
                for (final d in dates)
                  DropdownMenuItem(value: d, child: Text(d)),
              ],
              onChanged: (d) => setState(() => filter = d),
            ),
            gap,
            for (int i = 0; i < shown.length; i++) ...[
              if (i == 0 ||
                  dateLabel(shown[i].start) !=
                      dateLabel(shown[i - 1].start)) ...[
                Text(
                  dateLabel(shown[i].start),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                smallGap,
              ],
              _SessionTile(shown[i]),
              gap,
            ],
          ],
        ],
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  final Session session;
  const _SessionTile(this.session);
  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.surfaceContainer,
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => Detail(session)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(clock(session.start), style: heading),
                      Flag(sessionKind(session)),
                      if (session.cached) const Flag('OFFLINE'),
                    ],
                  ),
                  smallGap,
                  Note('${elapsed(session)}   •   ${session.count} pembacaan'),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    ),
  );
}

class Detail extends ConsumerStatefulWidget {
  final Session entry;
  const Detail(this.entry, {super.key});
  @override
  ConsumerState<Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<Detail> {
  late Future<Session> data = ref.read(auraProvider).detail(widget.entry);
  bool working = false;
  String? answer;
  Future<bool> confirm(String title, String body, String button) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(button),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> run(Future<void> Function() action) async {
    setState(() => working = true);
    try {
      await guard(context, action);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> ask(Session s, String intent) async {
    if (!await confirm(
          'Kirim ringkasan ke Gemini?',
          'Server akan menyusun ringkasan sensor, durasi, sumber, dan status model dari sesi ini untuk sekali permintaan. Hasil AI dapat keliru dan tidak menetapkan diagnosis.',
          'Setuju dan kirim',
        ) ||
        !mounted) {
      return;
    }
    setState(() => answer = null);
    await run(() async {
      final text = await ref.read(auraProvider).api!.ask(s, intent);
      if (mounted) setState(() => answer = text);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail sesi')),
    body: SafeArea(
      child: FutureBuilder<Session>(
        future: data,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: pagePad,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(explain(snap.error!)),
                    gap,
                    TextButton(
                      onPressed: () => setState(
                        () =>
                            data = ref.read(auraProvider).detail(widget.entry),
                      ),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final s = snap.data!, c = ref.read(auraProvider);
          final transitions = <Reading>[];
          for (final row in s.readings) {
            if (row.handler != transitions.lastOrNull?.handler ||
                row.prediction != transitions.lastOrNull?.prediction) {
              transitions.add(row);
            }
          }
          return ListView(
            padding: pagePad,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Flag(sessionKind(s)),
                  Flag(s.model == 'demo' ? 'MODEL DEMO' : 'MODEL PERANGKAT'),
                  if (s.cached) const Flag('CACHE OFFLINE'),
                ],
              ),
              gap,
              Text(dateLabel(s.start), style: heading),
              smallGap,
              Panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Pair('Perangkat', s.device),
                    Pair('Mulai', clock(s.start)),
                    Pair('Durasi', elapsed(s)),
                    Pair('Pembacaan', '${s.count}'),
                  ],
                ),
              ),
              gap,
              if (s.cached) ...[
                Note(
                  s.hasCompleteReadings
                      ? 'Salinan lokal dari sesi server. Sambungkan kembali untuk memperbarui data.'
                      : 'Ringkasan lokal tersedia. Pembacaan lengkap perlu diambil dari server.',
                ),
                TextButton(
                  onPressed: () => setState(
                    () => data = ref.read(auraProvider).detail(widget.entry),
                  ),
                  child: const Text('Muat ulang dari server'),
                ),
                gap,
              ],
              if (working) ...[const LinearProgressIndicator(), gap],
              FilledButton.icon(
                icon: const Icon(Icons.file_download_outlined),
                label: const Text('Ekspor CSV'),
                onPressed: s.count == 0 || !s.hasCompleteReadings || working
                    ? null
                    : () => run(() async {
                        final ok = await c.vault.export(s);
                        if (context.mounted && ok) {
                          toast(context, 'CSV tersimpan.');
                        }
                      }),
              ),
              gap,
              if (s.count == 0) const Note('Sesi ini belum memuat pembacaan.'),
              if (s.readings.isNotEmpty) ...[
                for (int i = 0; i < 3; i++) ...[
                  TelemetryChart(s.readings, i, summary: true),
                  gap,
                ],
                const Text('Perubahan status', style: heading),
                smallGap,
                Panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final r in transitions.take(30))
                        Pair(clock(r.at), r.mood.title),
                      if (transitions.length > 30)
                        const Note(
                          '30 perubahan pertama ditampilkan. CSV memuat seluruh sesi.',
                        ),
                    ],
                  ),
                ),
                gap,
                if (!c.config.simulation && s.end != null && !s.cached) ...[
                  const Text('Asisten Gemini', style: heading),
                  smallGap,
                  const Note(
                    'Pilih bantuan untuk sesi ini. Aplikasi akan meminta persetujuan sebelum mengirim data.',
                  ),
                  smallGap,
                  OutlinedButton(
                    onPressed: working ? null : () => ask(s, 'summary'),
                    child: const Text('Ringkasan sesi'),
                  ),
                  smallGap,
                  OutlinedButton(
                    onPressed: working ? null : () => ask(s, 'grounding'),
                    child: const Text('Panduan grounding'),
                  ),
                  smallGap,
                  OutlinedButton(
                    onPressed: working
                        ? null
                        : () => assistantPage(context, session: s),
                    child: const Text('Tanya Gemini tentang sesi ini'),
                  ),
                  gap,
                  if (answer != null) ...[Panel(SelectableText(answer!)), gap],
                ],
              ],
              if (s.end != null)
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('Hapus sesi'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.error,
                  ),
                  onPressed: working
                      ? null
                      : () async {
                          if (!await confirm(
                                'Hapus sesi ini?',
                                c.config.simulation
                                    ? 'Sesi simulasi ini akan dihapus dari HP.'
                                    : 'Sesi akan dihapus dari server, termasuk riwayat web dan salinan cache lokal. Tindakan ini tidak bisa dibatalkan.',
                                'Hapus',
                              ) ||
                              !mounted) {
                            return;
                          }
                          await run(() async {
                            await c.remove(s);
                            if (context.mounted) Navigator.pop(context);
                          });
                        },
                ),
            ],
          );
        },
      ),
    ),
  );
}
