import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/controller.dart';
import '../core/design.dart';
import '../core/material.dart';
import '../data/gateway.dart';
import '../data/models.dart';
import 'settings.dart';

Future<void> assistantPage(BuildContext context, {Session? session}) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GeminiAssistant(initialSession: session),
      ),
    );

class GeminiAssistant extends ConsumerStatefulWidget {
  final Session? initialSession;
  const GeminiAssistant({super.key, this.initialSession});

  @override
  ConsumerState<GeminiAssistant> createState() => _GeminiAssistantState();
}

class _GeminiAssistantState extends ConsumerState<GeminiAssistant> {
  final question = TextEditingController();
  late String selected = widget.initialSession?.id ?? '';
  bool working = false;
  String? answer, error;

  @override
  void dispose() {
    question.dispose();
    super.dispose();
  }

  Future<void> ask(Session? session, String intent) async {
    if (working) return;
    final input = question.text.trim();
    if (intent == 'question' && input.isEmpty) {
      setState(() => error = 'Tulis pertanyaan terlebih dahulu.');
      return;
    }
    final controller = ref.read(auraProvider);
    final client = controller.api;
    if (client == null) return;
    final consent = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kirim ke Gemini?'),
        content: Text(
          'Backend akan menyusun ringkasan ${session == null ? 'data pemantauan terbaru' : 'sesi yang dipilih'} '
          '${intent == 'question' ? 'dan mengirim pertanyaan yang kamu tulis ' : ''}'
          'untuk satu permintaan. Respons AI dapat keliru dan tidak menetapkan diagnosis.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Setuju dan kirim'),
          ),
        ],
      ),
    );
    if (consent != true || !mounted || controller.api != client) return;
    setState(() {
      working = true;
      answer = null;
      error = null;
    });
    try {
      final text = await client.askContext(
        session: session,
        intent: intent,
        question: intent == 'question' ? input : null,
      );
      if (mounted) setState(() => answer = text);
    } catch (e) {
      if (mounted) setState(() => error = explain(e));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(auraProvider);
    final sessions = {
      for (final s in c.history)
        if (s.end != null && s.count > 0 && s.device == c.config.device)
          s.id: s,
      if (widget.initialSession case final s?)
        if (s.end != null && s.count > 0 && s.device == c.config.device)
          s.id: s,
    };
    final current = sessions.containsKey(selected) ? selected : '';
    final session = sessions[current];
    final enabled =
        !working &&
        c.api != null &&
        !c.config.simulation &&
        (session != null || c.fresh);
    return Scaffold(
      appBar: AppBar(title: const Text('Asisten Gemini')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: pagePad,
              children: [
                const Text('Teman refleksi', style: title),
                smallGap,
                const Note(
                  'Ringkasan pemantauan, panduan grounding, dan pertanyaan tentang data AURA-Sense.',
                ),
                gap,
                if (c.config.simulation || c.api == null) ...[
                  Panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Note(
                          'Asisten menggunakan Gemini melalui backend. Pilih Perangkat untuk menyambungkan server. Data simulasi server juga dapat digunakan.',
                        ),
                        smallGap,
                        FilledButton(
                          onPressed: () => settingsPage(context),
                          child: const Text('Buka pengaturan'),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  DropdownButtonFormField<String>(
                    key: ValueKey(current),
                    initialValue: current,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Konteks data',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Pemantauan terbaru'),
                      ),
                      for (final item in sessions.values)
                        DropdownMenuItem(
                          value: item.id,
                          child: Text(
                            '${dateLabel(item.start)} • ${clock(item.start)} • ${item.source == 'simulation' ? 'Simulasi' : 'ESP32'}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: working
                        ? null
                        : (value) => setState(() {
                            selected = value ?? '';
                            answer = null;
                            error = null;
                          }),
                  ),
                  smallGap,
                  if (session == null)
                    Note(
                      c.fresh
                          ? 'Data terbaru tersedia • ${c.label}'
                          : 'Menunggu data terbaru dari backend.',
                    )
                  else
                    Note(
                      '${session.count} pembacaan • ${session.model == 'demo' ? 'MODEL DEMO' : 'MODEL TERVERIFIKASI'}',
                    ),
                  gap,
                  OutlinedButton.icon(
                    onPressed: enabled ? () => ask(session, 'summary') : null,
                    icon: const Icon(Icons.summarize_outlined),
                    label: Text(
                      session == null
                          ? 'Ringkasan pemantauan'
                          : 'Ringkasan sesi',
                    ),
                  ),
                  smallGap,
                  OutlinedButton.icon(
                    onPressed: enabled ? () => ask(session, 'grounding') : null,
                    icon: const Icon(Icons.air_rounded),
                    label: const Text('Panduan grounding'),
                  ),
                  gap,
                  TextField(
                    controller: question,
                    enabled: !working,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Pertanyaan untuk Gemini',
                      hintText: 'Apa yang terlihat dari data pemantauan saya?',
                    ),
                  ),
                  const Note(
                    'Hindari mencantumkan identitas pribadi di pertanyaan.',
                  ),
                  smallGap,
                  FilledButton.icon(
                    onPressed: enabled ? () => ask(session, 'question') : null,
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: Text(working ? 'Memproses…' : 'Tanya Gemini'),
                  ),
                  if (working) ...[gap, const LinearProgressIndicator()],
                  if (error != null) ...[gap, Panel(Note(error!))],
                  if (answer != null) ...[gap, Panel(SelectableText(answer!))],
                ],
                gap,
                const Note(
                  'Gemini adalah asisten wellness. Hasilnya tidak menetapkan diagnosis medis.',
                  center: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
