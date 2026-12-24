import 'dart:async';

import '../core/design.dart';
import '../core/material.dart';
import '../data/gateway.dart';
import '../data/models.dart';
import 'support.dart';

String alertStatus(Object? state) => switch (state) {
  'queued' => 'Dalam antrean',
  'dispatching' => 'Dalam proses pengiriman',
  'api_accepted' => 'Diterima API Telegram',
  'acknowledged' => 'Kontak mengonfirmasi bantuan',
  'failed' => 'Pengiriman gagal',
  'uncertain' => 'Status pengiriman tidak diketahui',
  'canceled' => 'Dibatalkan',
  'simulated' => 'Simulasi selesai tanpa kirim',
  _ => 'Status belum tersedia',
};

String alertKind(Json item) {
  final reason = switch (item['reason']) {
    'auto' => 'Otomatis',
    'test' => 'TEST',
    _ => 'Manual',
  };
  final source = item['source'] == 'simulation' ? 'Simulasi' : 'ESP32';
  return '$reason • $source';
}

String alertTime(Object? value) {
  final time = value is String ? DateTime.tryParse(value) : null;
  return time == null ? '—' : '${dateLabel(time)} • ${clock(time)}';
}

Future<void> alertHistoryPage(BuildContext context, Api api) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => _AlertHistory(api: api)));

Future<void> alertDetailPage(
  BuildContext context,
  Api api,
  String id, {
  Json? initial,
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => _AlertDetail(api: api, id: id, initial: initial),
  ),
);

class _AlertHistory extends StatefulWidget {
  const _AlertHistory({required this.api});
  final Api api;

  @override
  State<_AlertHistory> createState() => _AlertHistoryState();
}

class _AlertHistoryState extends State<_AlertHistory> {
  List<Json> items = [];
  int? offset;
  bool busy = false;
  String? failure;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await widget.api.support(
        'alerts',
        parameters: {'offset': more ? offset ?? 0 : 0},
      );
      if (mounted) {
        setState(() {
          final seen = more
              ? items.map((item) => item['alert_id']).toSet()
              : <Object?>{};
          items = [
            if (more) ...items,
            for (final item in supportItems(result))
              if (seen.add(item['alert_id'])) item,
          ];
          offset = result['next_offset'] as int?;
          failure = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          failure = supportError(error);
          if (accessDenied(error)) {
            items = [];
            offset = null;
          }
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Riwayat bantuan'),
      actions: [
        IconButton(
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
          tooltip: 'Muat ulang',
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: pagePad,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (failure != null) Note(failure!),
          if (failure != null && items.isNotEmpty)
            const Note('Menampilkan hasil terakhir yang berhasil dimuat.'),
          if (failure == null && !busy && items.isEmpty)
            const Note('Belum ada permintaan bantuan.'),
          for (final item in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(alertStatus(item['state'])),
              subtitle: Text(
                '${alertKind(item)}\n${alertTime(item['created_at'])}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await alertDetailPage(
                  context,
                  widget.api,
                  item['alert_id'] as String,
                  initial: item,
                );
                if (mounted) await load();
              },
            ),
          if (offset != null)
            OutlinedButton(
              onPressed: busy ? null : () => load(more: true),
              child: const Text('Muat lebih banyak'),
            ),
        ],
      ),
    ),
  );
}

class _AlertDetail extends StatefulWidget {
  const _AlertDetail({required this.api, required this.id, this.initial});
  final Api api;
  final String id;
  final Json? initial;

  @override
  State<_AlertDetail> createState() => _AlertDetailState();
}

class _AlertDetailState extends State<_AlertDetail> {
  late Json? item = widget.initial;
  Timer? refresh;
  bool busy = false;
  int requestVersion = 0;
  String? failure;

  @override
  void initState() {
    super.initState();
    load();
    refresh = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted &&
          (ModalRoute.isCurrentOf(context) ?? true) &&
          (WidgetsBinding.instance.lifecycleState == null ||
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed)) {
        load();
      }
    });
  }

  Future<void> load({bool cancel = false}) async {
    if (busy && !cancel) return;
    final version = ++requestVersion;
    busy = true;
    try {
      final result = cancel
          ? await widget.api.support(
              'alerts/${widget.id}/cancel',
              method: 'POST',
            )
          : await widget.api.support('alerts/${widget.id}');
      if (mounted && version == requestVersion) {
        setState(() {
          item = result;
          failure = null;
        });
      }
    } catch (error) {
      if (mounted && version == requestVersion) {
        setState(() {
          failure = supportError(error);
          if (accessDenied(error)) item = null;
        });
      }
    } finally {
      if (version == requestVersion) busy = false;
    }
  }

  @override
  void dispose() {
    refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alert = item;
    final jobs = alert == null ? <Json>[] : supportItems(alert, 'deliveries');
    return Scaffold(
      appBar: AppBar(title: const Text('Status bantuan')),
      body: ListView(
        padding: pagePad,
        children: [
          if (failure != null) ...[Note(failure!), gap],
          if (alert == null && failure == null) const LinearProgressIndicator(),
          if (alert != null) ...[
            Text(alertStatus(alert['state']), style: heading),
            Note('${alertKind(alert)} • ${alertTime(alert['created_at'])}'),
            if (alert['episode_opened_at'] != null)
              Note('Episode dimulai ${alertTime(alert['episode_opened_at'])}'),
            if (alert['location_requested'] == true &&
                jobs.every((job) => job['part'] != 'location'))
              const Note('Snapshot lokasi tidak tersedia.'),
            gap,
            if (jobs.any((job) => job['state'] == 'queued'))
              OutlinedButton.icon(
                onPressed: () async {
                  if (await supportConfirm(
                        context,
                        'Batalkan permintaan?',
                        'Bagian yang masih mengantre dapat dibatalkan.',
                        'Batalkan pengiriman',
                      ) &&
                      mounted) {
                    await load(cancel: true);
                  }
                },
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Batalkan yang masih mengantre'),
              ),
            for (final job in jobs)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${job['contact_name']} • ${job['part'] == 'location' ? "Lokasi" : "Pesan"}',
                ),
                subtitle: Text(
                  [
                    if (failure != null) 'Status terakhir yang diketahui',
                    alertStatus(job['state']),
                    if (job['acknowledged_at'] != null)
                      alertTime(job['acknowledged_at']),
                    if (job['last_error_code'] == 'contact_unreachable')
                      'Minta kontak membuka bot atau verifikasi ulang melalui undangan.',
                    if (job['last_error_code'] == 'rate_limited')
                      'Telegram membatasi laju pengiriman.',
                    if (job['last_error_code'] == 'location_unavailable')
                      'Snapshot sudah kedaluwarsa atau tidak tersedia.',
                    if ((job['attempt_count'] as int) > 0)
                      '${job['attempt_count']} percobaan',
                  ].join('\n'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
