import 'dart:async';
import '../core/material.dart';
import '../core/design.dart';
import '../data/models.dart';
import 'support.dart';

class Rebalance extends StatefulWidget {
  const Rebalance({super.key});
  @override
  State<Rebalance> createState() => _RebalanceState();
}

class _RebalanceState extends State<Rebalance> with WidgetsBindingObserver {
  final watch = Stopwatch();
  Timer? refresh;
  bool started = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && watch.isRunning) toggle();
  }

  void toggle() {
    if (watch.isRunning) {
      watch.stop();
      refresh?.cancel();
    } else {
      started = true;
      watch.start();
      refresh = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (mounted) setState(() {});
      });
    }
    setState(() {});
  }

  void stop() {
    refresh?.cancel();
    watch.stop();
    watch.reset();
    setState(() => started = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    refresh?.cancel();
    watch.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = watch.elapsed, phase = breathPhase(elapsed);
    final running = watch.isRunning;
    return ListView(
      padding: pagePad,
      children: [
        const Text('Rebalance', style: title),
        smallGap,
        const SupportButton(),
        smallGap,
        const Note('Panduan visual mandiri. Kamu bisa berhenti kapan saja.'),
        Center(
          child: Orb(
            color: context.tone(2),
            size: 308,
            phase: started ? phase.progress : .6,
          ),
        ),
        Text(
          running
              ? phase.label
              : started
              ? 'Dijeda'
              : 'Mulai saat siap',
          style: title,
          textAlign: TextAlign.center,
        ),
        smallGap,
        Center(
          child: Text(
            started
                ? '${phase.left} detik'
                : 'Tarik 4 dtk   /   Embuskan 6 dtk',
            style: TextStyle(
              color: context.colors.primary,
              fontSize: started ? 20 : 13,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
        ),
        gap,
        Note(
          'Durasi ${durationLabel(elapsed)}    •    ${elapsed.inSeconds ~/ breathCycleSeconds} siklus selesai',
          center: true,
        ),
        gap,
        FilledButton.icon(
          onPressed: toggle,
          icon: Icon(running ? Icons.pause_rounded : Icons.play_arrow_rounded),
          label: Text(
            running
                ? 'Jeda'
                : started
                ? 'Lanjutkan'
                : 'Mulai panduan',
          ),
        ),
        smallGap,
        if (started)
          OutlinedButton(onPressed: stop, child: const Text('Berhenti')),
        gap,
        const Note(
          'Animasi di HP tidak tersinkron dengan fase motor. Jika perangkat sedang memandu, ikuti satu panduan saja.',
          center: true,
        ),
      ],
    );
  }
}
