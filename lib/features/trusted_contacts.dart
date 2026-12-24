import 'package:flutter/services.dart';

import '../core/controller.dart';
import '../core/design.dart';
import '../core/material.dart';
import '../data/gateway.dart';
import '../data/models.dart';
import 'alert_history.dart';
import 'support.dart';

Future<void> trustedContactsPage(
  BuildContext context,
  AuraController controller,
) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) =>
        TrustedContacts(controller: controller, api: controller.api),
  ),
);

class TrustedContacts extends StatefulWidget {
  const TrustedContacts({
    super.key,
    required this.controller,
    required this.api,
  });

  final AuraController controller;
  final Api? api;

  @override
  State<TrustedContacts> createState() => _TrustedContactsState();
}

class _TrustedContactsState extends State<TrustedContacts> {
  Json? settings;
  List<Json> items = [];
  bool busy = false;
  String? failure;

  @override
  void initState() {
    super.initState();
    if (widget.api != null) run(load);
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      failure = null;
    });
    try {
      await action();
    } catch (error) {
      if (accessDenied(error)) {
        await cache(null);
        if (mounted) {
          setState(() {
            items = [];
            settings = null;
          });
        }
      }
      if (mounted) setState(() => failure = supportError(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> cache(Json? contact) async {
    try {
      await widget.controller.vault.writeSupportPhone(
        widget.api!.config,
        contact,
      );
    } catch (_) {
      // The local call shortcut is optional.
    }
  }

  Future<void> load() async {
    final api = widget.api!;
    final data = await Future.wait([
      api.support('trusted-contacts'),
      api.support('escalation/settings'),
    ]);
    final rows = supportItems(data[0]);
    await cache(primaryContact(rows));
    if (mounted) {
      setState(() {
        items = rows;
        settings = data[1];
      });
    }
  }

  Future<void> invite([Json? contact]) async {
    final fields = contact == null ? await contactForm(context) : null;
    if (contact == null && fields == null || !mounted) return;
    final endpoint = contact == null
        ? 'trusted-contacts/invitations'
        : 'trusted-contacts/${contact['id']}/invitation';
    await run(() async {
      final invitation = await widget.api!.support(
        endpoint,
        method: 'POST',
        body: fields,
      );
      if (!mounted) return;
      final url = invitation['url'] as String;
      final expiry = DateTime.parse(invitation['expires_at'] as String);
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Undangan Telegram'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bagikan secara pribadi. Tautan sekali pakai ini berlaku hingga ${clock(expiry)}.',
                ),
                smallGap,
                SelectableText(url),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (dialog.mounted) toast(dialog, 'Tautan disalin.');
              },
              child: const Text('Salin tautan'),
            ),
            TextButton(
              onPressed: () async {
                final shared = await widget.controller.vault.shareInvitation(
                  url,
                );
                if (!shared && dialog.mounted) {
                  toast(dialog, 'Salin tautan untuk membagikannya.');
                }
              },
              child: const Text('Bagikan'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
      if (mounted) await load();
    });
  }

  Future<void> edit(Json contact, String action) async {
    final path = 'trusted-contacts/${contact['id']}';
    if (action == 'invite') {
      await invite(contact);
      return;
    }
    if (action == 'test') {
      final result = await composeAlert(
        context,
        widget.controller,
        widget.api!,
        contact,
        settings!,
        test: true,
      );
      if (result != null && mounted) {
        await alertDetailPage(
          context,
          widget.api!,
          result['alert_id'] as String,
          initial: result,
        );
      }
      return;
    }
    if (action == 'revoke') {
      if (!await supportConfirm(
        context,
        'Cabut kontak?',
        'Pesan yang masih mengantre akan dibatalkan. Pesan yang telah dikirim masih dapat tersimpan di Telegram.',
        'Cabut kontak',
      )) {
        return;
      }
      await run(() async {
        await widget.api!.support(path, method: 'DELETE');
        await cache(null);
        await load();
      });
      return;
    }
    final data = action == 'primary'
        ? {'is_primary': true}
        : await contactForm(context, contact: contact);
    if (data == null || !mounted) return;
    await run(() async {
      await widget.api!.support(path, method: 'PATCH', body: data);
      await load();
    });
  }

  Future<void> change(String key, bool value) async {
    if (value) {
      final description = switch (key) {
        'location_enabled' =>
          'Lokasi hanya diambil saat kamu memilihnya pada permintaan tertentu. Penerima Telegram dapat menyimpan atau meneruskannya.',
        'allow_unanswered' =>
          'Izinkan pengiriman otomatis walaupun check-in belum tampil di HP. Server tetap memeriksa kualitas dan kesegaran data serta persetujuan kontak.',
        'include_secondary' =>
          'Izinkan kontak terverifikasi tambahan menerima eskalasi hardware yang sama.',
        _ =>
          'Izinkan check-in saat persyaratan terpenuhi. Kontak terverifikasi dapat dihubungi setelah hitung mundur jika semua kondisi terpenuhi.',
      };
      if (!await supportConfirm(
        context,
        'Aktifkan pilihan ini?',
        description,
        'Saya setuju',
      )) {
        return;
      }
    }
    if (!mounted) return;
    await saveSettings({key: value});
  }

  Future<void> saveSettings(Json body) => run(() async {
    final updated = await widget.api!.support(
      'escalation/settings',
      method: 'PATCH',
      body: body,
    );
    if (mounted) setState(() => settings = updated);
  });

  Future<void> changeDuration() async {
    var input = settings?['panic_duration_minutes']?.toString() ?? '';
    final form = GlobalKey<FormState>();
    final minutes = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Durasi panik untuk eskalasi'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: input,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 2,
            decoration: const InputDecoration(
              labelText: 'Durasi (menit)',
              helperText: 'Pilih 1–30 menit berturut-turut.',
            ),
            onChanged: (value) => input = value,
            validator: (value) {
              final minutes = int.tryParse(value ?? '');
              return minutes != null && minutes >= 1 && minutes <= 30
                  ? null
                  : 'Masukkan angka 1–30.';
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialog, int.parse(input));
              }
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (mounted && minutes != null) {
      await saveSettings({'panic_duration_minutes': minutes});
    }
  }

  Widget setting(String key, String title, bool enabled, {String? detail}) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: detail == null ? null : Note(detail),
        value: settings?[key] == true,
        onChanged: enabled && !busy ? (on) => change(key, on) : null,
      );

  @override
  Widget build(BuildContext context) {
    final data = settings;
    final hardware = data?['hardware_auto_available'] == true;
    final fixture = data?['fixture_available'] == true;
    final bot = data?['telegram_ready'] == true;
    final online = failure == null;
    final minutes = data?['panic_duration_minutes'] as int?;
    final defaultSeconds = data?['alert_after_s'];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kontak terpercaya'),
        actions: [
          if (widget.api != null)
            IconButton(
              onPressed: busy ? null : () => run(load),
              icon: const Icon(Icons.refresh),
              tooltip: 'Muat ulang kontak',
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: pagePad,
            children: [
              if (widget.api == null)
                const Note(
                  'Hubungkan aplikasi ke backend melalui Pengaturan untuk mengelola kontak Telegram.',
                ),
              if (busy) const LinearProgressIndicator(),
              if (failure != null) ...[Note(failure!), smallGap],
              if (data != null) ...[
                if (!bot) const Note('Telegram belum dikonfigurasi di server.'),
                if (items.isEmpty)
                  const Note(
                    'Belum ada kontak. Tambahkan seseorang yang bersedia menerima permintaan bantuan.',
                  ),
                for (final contact in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person_outline),
                    title: Text(contact['display_name'] as String),
                    subtitle: Text(switch (contact['status']) {
                      'verified' when contact['is_primary'] == true =>
                        'Terverifikasi • Utama',
                      'verified' => 'Terverifikasi',
                      'revoked' => 'Dicabut',
                      _ => 'Menunggu persetujuan',
                    }),
                    trailing: contact['status'] == 'revoked'
                        ? null
                        : PopupMenuButton<String>(
                            enabled: online && !busy,
                            onSelected: (action) => edit(contact, action),
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'rename',
                                child: Text('Edit kontak'),
                              ),
                              if (contact['status'] == 'pending' && bot)
                                const PopupMenuItem(
                                  value: 'invite',
                                  child: Text('Buat ulang undangan'),
                                ),
                              if (contact['status'] == 'verified' &&
                                  contact['is_primary'] != true)
                                const PopupMenuItem(
                                  value: 'primary',
                                  child: Text('Jadikan utama'),
                                ),
                              if (contact['status'] == 'verified' && bot)
                                const PopupMenuItem(
                                  value: 'test',
                                  child: Text('Uji Telegram'),
                                ),
                              const PopupMenuItem(
                                value: 'revoke',
                                child: Text('Cabut kontak'),
                              ),
                            ],
                          ),
                  ),
                gap,
                FilledButton.icon(
                  onPressed: bot && online && !busy ? () => invite() : null,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Tambah kontak'),
                ),
                gap,
                if (hardware || fixture)
                  setting(
                    'auto_enabled',
                    fixture ? 'Check-in simulasi' : 'Eskalasi otomatis',
                    online,
                    detail: fixture
                        ? 'Fixture SIMULASI. Pengiriman TEST perlu dikonfirmasi pada check-in terkait.'
                        : 'Check-in muncul menjelang batas durasi.',
                  )
                else ...[
                  const Note(
                    'Eskalasi hardware nonaktif. Server memerlukan bukti inferensi yang segar dan terverifikasi.',
                  ),
                  if (data['auto_enabled'] == true)
                    TextButton(
                      onPressed: online && !busy
                          ? () => change('auto_enabled', false)
                          : null,
                      child: const Text('Cabut izin eskalasi tersimpan'),
                    ),
                ],
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Durasi panik untuk eskalasi'),
                  subtitle: Text(
                    minutes != null
                        ? '$minutes menit berturut-turut'
                        : defaultSeconds is int
                        ? 'Default server • $defaultSeconds detik'
                        : 'Gunakan default server',
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: online && !busy ? changeDuration : null,
                ),
                if (hardware)
                  setting(
                    'allow_unanswered',
                    'Izinkan saat aplikasi tidak terbuka',
                    online && data['auto_enabled'] == true,
                  ),
                if (hardware)
                  setting(
                    'include_secondary',
                    'Sertakan kontak tambahan',
                    online,
                  ),
                setting(
                  'location_enabled',
                  'Izinkan opsi berbagi lokasi',
                  online,
                  detail:
                      'Izin Android diminta saat kamu memilih lokasi pada permintaan.',
                ),
                if (widget.api != null)
                  OutlinedButton.icon(
                    onPressed: () => alertHistoryPage(context, widget.api!),
                    icon: const Icon(Icons.history),
                    label: const Text('Riwayat bantuan'),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<Json?> contactForm(BuildContext context, {Json? contact}) =>
    showDialog<Json>(
      context: context,
      builder: (_) => _ContactForm(contact: contact),
    );

class _ContactForm extends StatefulWidget {
  const _ContactForm({this.contact});
  final Json? contact;

  @override
  State<_ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<_ContactForm> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(
    text: widget.contact?['display_name'] as String?,
  );
  late final phone = TextEditingController(
    text: widget.contact?['phone'] as String?,
  );
  final inviter = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    inviter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.contact == null ? 'Tambah kontak' : 'Edit kontak'),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: name,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Nama kontak'),
              validator: (value) => value?.trim().isNotEmpty == true
                  ? null
                  : 'Nama kontak diperlukan.',
            ),
            if (widget.contact == null)
              TextFormField(
                controller: inviter,
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: 'Namamu di pesan Telegram',
                ),
                validator: (value) => value?.trim().isNotEmpty == true
                    ? null
                    : 'Nama pengundang diperlukan.',
              ),
            TextFormField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Nomor telepon opsional',
                helperText: 'Untuk panggilan manual dari HP.',
              ),
              validator: (value) =>
                  value == null ||
                      value.trim().isEmpty ||
                      RegExp(r'^\+?[0-9]{5,18}$').hasMatch(value.trim())
                  ? null
                  : 'Gunakan angka dan tanda + opsional.',
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState?.validate() != true) return;
          Navigator.pop(context, <String, dynamic>{
            'display_name': name.text.trim(),
            if (widget.contact == null) 'inviter_name': inviter.text.trim(),
            'phone': phone.text.trim().isEmpty ? null : phone.text.trim(),
          });
        },
        child: Text(widget.contact == null ? 'Buat undangan' : 'Simpan'),
      ),
    ],
  );
}
