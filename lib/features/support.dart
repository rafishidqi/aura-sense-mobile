import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/controller.dart';
import '../core/design.dart';
import '../core/material.dart';
import '../data/gateway.dart';
import '../data/models.dart';
import 'alert_history.dart';
import 'trusted_contacts.dart';

String supportError(Object error) {
  if (error is DioException) {
    final body = error.response?.data;
    final status = error.response?.statusCode;
    if ((status == 409 || status == 422 || status == 503) &&
        body is Json &&
        body['detail'] is String) {
      return body['detail'] as String;
    }
    if (status == 404) {
      return 'Fitur kontak terpercaya belum tersedia di server ini.';
    }
    if (offlineCacheAllowed(error)) {
      return 'Server tidak dapat dihubungi. Periksa koneksi.';
    }
  }
  return explain(error);
}

List<Json> supportItems(Json body, [String key = 'items']) =>
    (body[key] as List<dynamic>).cast<Json>();

Json? primaryContact(List<Json> contacts) => contacts
    .where((item) => item['status'] == 'verified' && item['is_primary'] == true)
    .firstOrNull;

Future<bool> supportConfirm(
  BuildContext context,
  String title,
  String text,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<void> phoneFallback(
  BuildContext context,
  AuraController controller, {
  String? message,
  bool useCache = true,
}) async {
  Json? saved;
  if (useCache && !controller.config.simulation) {
    try {
      saved = await controller.vault.readSupportPhone(controller.config);
    } catch (_) {
      // The OS dialer is available even when secure storage is unavailable.
    }
  }
  if (!context.mounted) return;
  final name = saved?['display_name'] as String?;
  final phone = saved?['phone'] as String?;
  final dial = await supportConfirm(
    context,
    'Hubungi secara manual',
    [
      ?message,
      if (phone != null) 'Nomor tersimpan untuk $name • $phone',
      'Kamu dapat memilih nomor dan memulai panggilan dari aplikasi telepon.',
    ].join('\n\n'),
    'Buka telepon',
  );
  if (dial && context.mounted) {
    final opened = await controller.vault.dialSupport(phone);
    if (!opened && context.mounted) {
      toast(
        context,
        phone == null
            ? 'Buka aplikasi telepon di HP kamu.'
            : 'Hubungi $name di $phone.',
      );
    }
  }
}

class SupportButton extends ConsumerStatefulWidget {
  const SupportButton({super.key});

  @override
  ConsumerState<SupportButton> createState() => _SupportButtonState();
}

class _SupportButtonState extends ConsumerState<SupportButton> {
  bool busy = false;

  Future<void> help() async {
    setState(() => busy = true);
    try {
      await openHelp(context, ref.read(auraProvider));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: busy ? null : help,
    icon: const Icon(Icons.volunteer_activism_outlined),
    label: Text(busy ? 'Memeriksa kontak…' : 'Minta bantuan'),
  );
}

Future<void> openHelp(
  BuildContext context,
  AuraController controller, {
  String? episodeId,
}) async {
  final api = controller.api;
  if (api == null) {
    await phoneFallback(
      context,
      controller,
      message: 'Simulasi lokal tidak terhubung ke Telegram.',
    );
    return;
  }
  try {
    final responses = await Future.wait([
      api.support('escalation/settings'),
      api.support('trusted-contacts'),
    ]);
    final settings = responses[0];
    final contact = primaryContact(supportItems(responses[1]));
    if (!context.mounted || controller.api != api) return;
    unawaited(
      controller.vault
          .writeSupportPhone(api.config, contact)
          .catchError((Object _) {}),
    );
    if (settings['telegram_ready'] != true) {
      await phoneFallback(
        context,
        controller,
        message: 'Telegram belum dikonfigurasi di server.',
      );
      return;
    }
    if (contact == null) {
      final open = await supportConfirm(
        context,
        'Belum ada kontak terverifikasi',
        'Tambahkan kontak dan tunggu persetujuannya melalui Telegram.',
        'Buka Kontak terpercaya',
      );
      if (open && context.mounted) {
        await trustedContactsPage(context, controller);
      }
      return;
    }
    final result = await composeAlert(
      context,
      controller,
      api,
      contact,
      settings,
      test: settings['manual_available'] != true,
      offerPhone: true,
      episodeId: episodeId,
    );
    if (result != null && context.mounted) {
      await alertDetailPage(
        context,
        api,
        result['alert_id'] as String,
        initial: result,
      );
    }
  } catch (error) {
    if (!context.mounted || controller.api != api) return;
    if (accessDenied(error)) {
      unawaited(
        controller.vault
            .writeSupportPhone(api.config, null)
            .catchError((Object _) {}),
      );
    }
    await phoneFallback(
      context,
      controller,
      message: supportError(error),
      useCache: !accessDenied(error),
    );
  }
}

Future<Json?> composeAlert(
  BuildContext context,
  AuraController controller,
  Api api,
  Json contact,
  Json settings, {
  bool test = false,
  bool offerPhone = false,
  String? episodeId,
}) => showDialog<Json>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _ComposeAlert(
    controller: controller,
    api: api,
    contact: contact,
    settings: settings,
    test: test,
    offerPhone: offerPhone,
    episodeId: episodeId,
  ),
);

class _ComposeAlert extends StatefulWidget {
  const _ComposeAlert({
    required this.controller,
    required this.api,
    required this.contact,
    required this.settings,
    required this.test,
    required this.offerPhone,
    required this.episodeId,
  });

  final AuraController controller;
  final Api api;
  final Json contact, settings;
  final bool test, offerPhone;
  final String? episodeId;

  @override
  State<_ComposeAlert> createState() => _ComposeAlertState();
}

class _ComposeAlertState extends State<_ComposeAlert> {
  late final String key = base64Url.encode(
    List<int>.generate(24, (_) => random.nextInt(256)),
  );
  final random = Random.secure();
  bool include = false, busy = false;
  Json? request;
  String? error;

  Future<void> send() async {
    setState(() => busy = true);
    try {
      if (request == null) {
        final location = include
            ? await widget.controller.vault.supportLocation()
            : null;
        if (!mounted) return;
        request = {
          'device_id': widget.api.config.device,
          'confirmed': true,
          'idempotency_key': key,
          'include_location': include,
          'location': ?location,
        };
      }
      final id = widget.contact['id'] as String;
      final episode = widget.episodeId;
      final result = widget.test
          ? await widget.api.support(
              'trusted-contacts/$id/test',
              method: 'POST',
              body: request,
            )
          : episode == null
          ? await widget.api.support(
              'alerts',
              method: 'POST',
              body: {
                ...request!,
                'contact_ids': [id],
              },
            )
          : await widget.api.support(
              'episodes/$episode/check-in',
              method: 'POST',
              body: {
                'decision': 'help_requested',
                'alert': request,
                'contact_ids': [id],
              },
            );
      if (mounted) Navigator.pop(context, result);
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = offlineCacheAllowed(failure)
              ? 'Status permintaan belum diketahui. Coba lagi dengan permintaan yang sama atau periksa riwayat bantuan.'
              : supportError(failure);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(
        widget.test ? 'Kirim pesan TEST?' : 'Minta bantuan sekarang?',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Penerima Telegram • ${widget.contact['display_name']}'),
            if (widget.test)
              const Note(
                'Pada mode ini, pesan Telegram diberi label TEST / SIMULASI.',
              ),
            if (widget.settings['location_enabled'] == true)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sertakan lokasi sekali ini'),
                subtitle: const Text(
                  'Pengambilan lokasi dapat menambah waktu. Penerima dapat menyimpan atau meneruskannya.',
                ),
                value: include,
                onChanged: busy || request != null
                    ? null
                    : (selected) => setState(() => include = selected == true),
              )
            else
              const Note('Lokasi tidak disertakan.'),
            if (busy) const LinearProgressIndicator(),
            if (error != null) Text(error!),
          ],
        ),
      ),
      actions: [
        if (widget.offerPhone)
          TextButton(
            onPressed: busy
                ? null
                : () => phoneFallback(context, widget.controller),
            child: const Text('Buka telepon'),
          ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(request == null ? 'Batal' : 'Tutup'),
        ),
        FilledButton(
          onPressed: busy ? null : send,
          child: Text(
            error != null
                ? 'Coba lagi'
                : widget.test
                ? 'Kirim TEST'
                : 'Kirim SOS sekarang',
          ),
        ),
      ],
    ),
  );
}

class CheckInBanner extends StatefulWidget {
  const CheckInBanner({super.key, required this.controller, required this.api});

  final AuraController controller;
  final Api api;

  @override
  State<CheckInBanner> createState() => _CheckInBannerState();
}

class _CheckInBannerState extends State<CheckInBanner>
    with WidgetsBindingObserver {
  final elapsed = Stopwatch();
  WebSocketChannel? socket;
  Timer? timer;
  Json? episode;
  Duration remaining = Duration.zero;
  bool foreground = false,
      currentRoute = false,
      connecting = false,
      busy = false;
  String? presented;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    currentRoute = ModalRoute.isCurrentOf(context) ?? true;
    updateListener();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => foreground = state == AppLifecycleState.resumed);
    updateListener();
  }

  void updateListener() {
    if (!foreground || !currentRoute) {
      timer?.cancel();
      timer = null;
      final old = socket;
      socket = null;
      unawaited(old?.sink.close());
      episode = null;
      return;
    }
    if (timer != null) return;
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (episode != null) setState(() {});
      if (socket == null) unawaited(connect());
    });
    unawaited(connect());
  }

  Future<void> connect() async {
    if (connecting || !foreground || !currentRoute) return;
    connecting = true;
    try {
      final next = await widget.api.supportEvents();
      if (!mounted || !foreground || !currentRoute) {
        await next.sink.close();
        return;
      }
      socket = next;
      void disconnected() {
        if (mounted && socket == next) {
          setState(() {
            socket = null;
            episode = null;
          });
        }
      }

      next.stream.listen(
        (raw) {
          if (mounted && socket == next) {
            try {
              final message = jsonDecode(raw as String) as Json;
              if (message['type'] == 'episode') {
                accept(message['episode'] as Json?);
              }
            } catch (_) {
              disconnected();
              unawaited(next.sink.close());
            }
          }
        },
        onError: (Object _) => disconnected(),
        onDone: disconnected,
      );
    } catch (_) {
      // REST also restores the check-in when a proxy cannot upgrade to WebSocket.
      try {
        final result = await widget.api.support('episodes/active');
        if (mounted && foreground && currentRoute) {
          accept(result['episode'] as Json?);
        }
      } catch (_) {
        if (mounted) setState(() => episode = null);
      }
    } finally {
      connecting = false;
    }
  }

  void accept(Json? item) {
    final visible = item != null && item['checkin_state'] == 'pending';
    setState(() {
      episode = visible ? item : null;
      if (visible) {
        final deadline = DateTime.parse(item['checkin_deadline'] as String);
        remaining = deadline.difference(
          DateTime.parse(item['server_time'] as String),
        );
        elapsed
          ..reset()
          ..start();
      }
    });
    if (visible && item['shown'] != true && presented != item['id']) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted ||
            !foreground ||
            !currentRoute ||
            episode?['id'] != item['id']) {
          return;
        }
        try {
          await decide(item['id'] as String, 'presented');
          presented = item['id'] as String;
        } catch (_) {
          // Only the server's durable receipt allows an automatic timeout.
        }
      });
    }
  }

  Future<Json> decide(String id, String action) => widget.api.support(
    'episodes/$id/check-in',
    method: 'POST',
    body: {
      'decision': action,
      if (action == 'arm_test') 'test_confirmed': true,
    },
  );

  Future<void> act(String id, String action) async {
    setState(() => busy = true);
    try {
      if (action == 'arm_test') {
        final allowed = await supportConfirm(
          context,
          'Aktifkan pengiriman TEST?',
          'Jika check-in berakhir saat fixture masih aktif, bot akan mengirim TEST ke kontak utama yang terverifikasi.',
          'Izinkan satu TEST',
        );
        if (!allowed || !mounted) return;
      }
      final result = await decide(id, action);
      if (mounted) accept(result);
    } catch (error) {
      if (mounted) toast(context, supportError(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    final active = socket;
    socket = null;
    unawaited(active?.sink.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = episode;
    final left = (remaining - elapsed.elapsed).inMilliseconds;
    if (!foreground || !currentRoute || item == null || left <= 0) {
      return const SizedBox.shrink();
    }
    final id = item['id'] as String;
    final simulated = item['source'] == 'simulation';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${simulated ? "Check-in SIMULASI" : "Check-in"} • ${(left / 1000).ceil()} dtk',
              style: heading,
            ),
            const Text(
              'Pola yang dipantau masih berlangsung. Apakah kamu ingin menghubungi orang terpercaya?',
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: busy ? null : () => act(id, 'feeling_better'),
                  child: const Text('Saya sudah lebih baik'),
                ),
                if (!simulated)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => openHelp(
                            context,
                            widget.controller,
                            episodeId: id,
                          ),
                    child: const Text('Hubungi sekarang'),
                  )
                else if (item['test_armed'] == true)
                  const Chip(label: Text('TEST disetujui'))
                else
                  TextButton(
                    onPressed: busy ? null : () => act(id, 'arm_test'),
                    child: const Text('Izinkan TEST Telegram'),
                  ),
                TextButton(
                  onPressed: busy ? null : () => act(id, 'canceled'),
                  child: const Text('Batal'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
