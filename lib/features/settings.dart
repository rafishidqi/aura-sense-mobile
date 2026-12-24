import '../core/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/design.dart';
import '../core/controller.dart';
import '../data/gateway.dart';
import '../data/models.dart';
import 'trusted_contacts.dart';

Future<void> settingsPage(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => const Setup()));

class Setup extends ConsumerStatefulWidget {
  final bool first;
  const Setup({super.key, this.first = false});
  @override
  ConsumerState<Setup> createState() => _SetupState();
}

class _SetupState extends ConsumerState<Setup> {
  late Settings initial = ref.read(auraProvider).config;
  late bool sim = initial.simulation, alerts = initial.alerts;
  late String theme = initial.theme;
  late final url = TextEditingController(text: initial.url),
      device = TextEditingController(text: initial.device),
      token = TextEditingController(text: initial.token);
  bool working = false, hidden = true;
  String? message;
  @override
  void dispose() {
    url.dispose();
    device.dispose();
    token.dispose();
    super.dispose();
  }

  Settings get updated => Settings(
    simulation: sim,
    device: device.text.trim(),
    url: url.text.trim().replaceFirst(RegExp(r'/+$'), ''),
    token: token.text.trim(),
    theme: theme,
    alerts: alerts,
  );
  Future<void> submit({bool probe = false}) async {
    final c = ref.read(auraProvider), s = updated;
    if (!sim) {
      final issue =
          urlError(s.url) ??
          (!validId(s.device) ? 'ID perangkat tidak valid.' : null) ??
          (s.token.isEmpty ? 'Isi token akses perangkat dari backend.' : null);
      if (issue != null) {
        setState(() => message = issue);
        return;
      }
    }
    setState(() {
      working = true;
      message = null;
    });
    try {
      if (probe) {
        final client = Api(s);
        try {
          final row = await client.latest();
          if (row != null) {
            final parsed = Reading.parse(row, requireTime: true);
            if (parsed == null || parsed.device != s.device) {
              throw const FormatException();
            }
          }
          message = row == null
              ? 'API tersambung. Menunggu data perangkat.'
              : 'API tersambung. Format data sesuai.';
        } finally {
          client.close();
        }
      } else {
        await c.configure(s);
        if (!widget.first && mounted) Navigator.pop(context);
      }
    } catch (e) {
      message = e is StateError ? e.message : explain(e);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(
      auraProvider.select((a) => a.active != null || a.busy),
    );
    final first = widget.first;
    return Scaffold(
      appBar: first ? null : AppBar(title: const Text('Pengaturan')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 590),
            child: ListView(
              padding: pagePad,
              children: [
                if (first) ...[
                  const SizedBox(height: 15),
                  const Center(child: Text('AURA-Sense', style: heading)),
                  Center(child: Orb(color: context.colors.primary, size: 190)),
                  const Text(
                    'Breathe. Pause.\nRebalance.',
                    style: TextStyle(
                      fontSize: 34,
                      letterSpacing: -1.5,
                      height: 1.16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  gap,
                  const Note(
                    'Tempelkan ujung jari ke sensor untuk memantau sesi. Kamu juga bisa menjelajahi aplikasi dengan data simulasi tanpa perangkat.',
                  ),
                  gap,
                ] else ...[
                  const Text('Sumber data', style: heading),
                  gap,
                ],
                if (locked) ...[
                  const Note(
                    'Akhiri sesi aktif sebelum mengganti sumber atau perangkat.',
                  ),
                  smallGap,
                ],
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: true,
                      label: Text('Simulasi'),
                      icon: Icon(Icons.science_outlined),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('Perangkat'),
                      icon: Icon(Icons.sensors_rounded),
                    ),
                  ],
                  selected: {sim},
                  showSelectedIcon: false,
                  onSelectionChanged: locked || working
                      ? null
                      : (v) => setState(() {
                          sim = v.single;
                          message = null;
                        }),
                ),
                gap,
                if (!sim) ...[
                  TextField(
                    controller: url,
                    enabled: !locked && !working,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'URL FastAPI',
                      hintText: 'https://api.contoh.id',
                      helperText: 'Alamat server AURA-Sense',
                    ),
                    onChanged: (v) {
                      if (token.text.isNotEmpty) token.clear();
                      setState(() => message = null);
                    },
                  ),
                  gap,
                  TextField(
                    controller: device,
                    enabled: !locked && !working,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'ID perangkat',
                      helperText: 'ID yang diberikan tim backend',
                    ),
                    onChanged: (_) => setState(() => message = null),
                  ),
                  gap,
                  TextField(
                    controller: token,
                    enabled: !working,
                    obscureText: hidden,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'Token akses',
                      helperText: 'Token untuk ID perangkat tersebut',
                      suffixIcon: IconButton(
                        onPressed: () => setState(() => hidden = !hidden),
                        tooltip: 'Tampilkan atau sembunyikan token',
                        icon: Icon(
                          hidden
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    onChanged: (_) => setState(() => message = null),
                  ),
                  smallGap,
                  const Note(
                    'Aplikasi mengambil data sensor melalui FastAPI. Broker, port, topik, dan kredensial MQTT diatur oleh tim backend agar semua klien membaca data yang sama.',
                  ),
                  smallGap,
                  OutlinedButton.icon(
                    onPressed: working ? null : () => submit(probe: true),
                    icon: const Icon(Icons.wifi_tethering),
                    label: const Text('Tes koneksi API'),
                  ),
                  gap,
                ] else ...[
                  const Note(
                    'Simulasi berjalan di HP. Aplikasi menyimpan 12 sesi simulasi terakhir secara lokal, masing-masing hingga satu jam.',
                  ),
                  gap,
                ],
                if (!first) ...[
                  const Text('Tampilan', style: heading),
                  smallGap,
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final entry in const {
                        'dark': 'Gelap',
                        'light': 'Terang',
                        'system': 'Sistem',
                      }.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: theme == entry.key,
                          onSelected: (_) => setState(() => theme = entry.key),
                        ),
                    ],
                  ),
                  gap,
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Notifikasi panduan'),
                    subtitle: const Note(
                      'Hanya untuk perubahan status dari perangkat saat aplikasi aktif.',
                    ),
                    value: alerts,
                    onChanged: (on) async {
                      if (!on) {
                        setState(() => alerts = false);
                        return;
                      }
                      await guard(context, () async {
                        final allowed = await ref
                            .read(auraProvider)
                            .vault
                            .permission();
                        if (mounted) {
                          setState(() {
                            alerts = allowed;
                            if (!allowed) {
                              message = 'Izin notifikasi belum diberikan.';
                            }
                          });
                        }
                      });
                    },
                  ),
                  gap,
                  const Text('Privasi dan data', style: heading),
                  smallGap,
                  OutlinedButton.icon(
                    onPressed: working
                        ? null
                        : () => trustedContactsPage(
                            context,
                            ref.read(auraProvider),
                          ),
                    icon: const Icon(Icons.people_outline),
                    label: const Text('Kontak terpercaya'),
                  ),
                  smallGap,
                  const Note(
                    'Riwayat perangkat dikelola server dan salinan terakhir disimpan secara lokal untuk akses offline. Hapus sesi melalui Insights. Asisten menerima ringkasan setelah kamu setuju.',
                  ),
                  if (!initial.simulation)
                    TextButton.icon(
                      onPressed: working
                          ? null
                          : () async {
                              final allowed = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Hapus cache riwayat?'),
                                  content: const Text(
                                    'Salinan offline perangkat ini akan dihapus dari aplikasi. Riwayat server dapat dimuat kembali saat terhubung.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Batal'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Hapus cache'),
                                    ),
                                  ],
                                ),
                              );
                              if (allowed == true && context.mounted) {
                                await guard(context, () async {
                                  await ref
                                      .read(auraProvider)
                                      .clearHistoryCache();
                                  if (context.mounted) {
                                    toast(context, 'Cache riwayat dihapus.');
                                  }
                                });
                              }
                            },
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: const Text('Hapus cache riwayat'),
                    ),
                  gap,
                ],
                if (message != null) ...[Panel(Text(message!)), gap],
                FilledButton(
                  onPressed: working ? null : () => submit(),
                  child: Text(
                    working
                        ? 'Memproses…'
                        : first
                        ? (sim ? 'Mulai simulasi' : 'Hubungkan perangkat')
                        : 'Simpan pengaturan',
                  ),
                ),
                gap,
                const Note(
                  'AURA-Sense adalah prototipe pendamping. Hasil model tidak menetapkan diagnosis medis.',
                  center: true,
                ),
                if (!first) ...[
                  gap,
                  const Note(
                    'AURA-Sense 1.0.0   /   Made in STM',
                    center: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
