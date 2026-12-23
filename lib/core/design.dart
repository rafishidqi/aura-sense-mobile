import 'dart:math' as math;
import 'dart:ui' as ui;
import 'material.dart';
import '../data/models.dart';
import '../data/gateway.dart';

const sky = Color(0xFF9AD6E8),
    ocean = Color(0xFF477FA1),
    lavender = Color(0xFFB7C3E7),
    navy = Color(0xFF101923),
    slate = Color(0xFF1E2D3D),
    cloud = Color(0xFFEFF5F8);
const names = ['Detak jantung', 'Estimasi SpO₂', 'Kelembapan napas'];
const shorts = ['Detak', 'SpO₂', 'Uap napas'];
const units = ['bpm', '%', '%'];
const icons = [
  Icons.favorite_outline_rounded,
  Icons.water_drop_outlined,
  Icons.air_rounded,
];
const gap = SizedBox(height: 16), smallGap = SizedBox(height: 8);
const pagePad = EdgeInsets.fromLTRB(20, 12, 20, 28);
const heading = TextStyle(
  fontWeight: FontWeight.w700,
  fontSize: 21,
  letterSpacing: -.6,
  height: 1.28,
);
const title = TextStyle(
  fontWeight: FontWeight.w700,
  fontSize: 28,
  letterSpacing: -1,
  height: 1.22,
);

ThemeData auraTheme(bool dark) {
  final bg = dark ? navy : cloud;
  final fg = dark ? cloud : navy;
  final primary = dark ? sky : const Color(0xff225F7E);
  final card = dark ? const Color(0xff192838) : Colors.white;
  final colors =
      ColorScheme.fromSeed(
        seedColor: ocean,
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        surface: bg,
        onSurface: fg,
        primary: primary,
        onPrimary: dark ? navy : Colors.white,
        surfaceContainer: card,
        outlineVariant: dark
            ? const Color(0xFF304050)
            : const Color(0xffdce7ed),
        onSurfaceVariant: dark
            ? const Color(0xffaabfce)
            : const Color(0xff476275),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: bg,
    fontFamily: 'Plus Jakarta Sans',
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: heading.copyWith(
        color: fg,
        fontFamily: 'Plus Jakarta Sans',
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: bg,
      indicatorColor: primary.withValues(alpha: .16),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontFamily: 'Plus Jakarta Sans',
          color: states.contains(WidgetState.selected)
              ? primary
              : colors.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        textStyle: const TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

extension Look on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  bool get dark => colors.brightness == Brightness.dark;
  Color tone(int i) => dark
      ? [const Color(0xFFFFB8AE), sky, lavender][i]
      : [
          const Color(0xffaa4641),
          const Color(0xff216582),
          const Color(0xff6556A2),
        ][i];
  Color tint(Mood mood) => switch (mood) {
    Mood.confirmed ||
    Mood.pending ||
    Mood.uncertain => dark ? const Color(0xFFFFC696) : const Color(0xFF96531E),
    Mood.recovery => tone(2),
    Mood.disconnected ||
    Mood.contact ||
    Mood.stale ||
    Mood.waiting => colors.onSurfaceVariant,
    _ => colors.primary,
  };
}

void toast(BuildContext c, String text) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> guard(BuildContext c, Future<void> Function() work) async {
  try {
    await work();
  } catch (e) {
    if (c.mounted) toast(c, explain(e));
  }
}

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  const Panel(
    this.child, {
    super.key,
    this.color,
    this.padding = const EdgeInsets.all(17),
  });
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: color ?? context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(23),
      border: Border.all(
        color: context.colors.outlineVariant.withValues(alpha: .66),
      ),
    ),
    padding: padding,
    child: child,
  );
}

class Note extends StatelessWidget {
  final String text;
  final bool center;
  final Color? color;
  const Note(this.text, {super.key, this.center = false, this.color});
  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: center ? TextAlign.center : null,
    style: TextStyle(
      fontSize: 13,
      height: 1.55,
      color: color ?? context.colors.onSurfaceVariant,
    ),
  );
}

class Pair extends StatelessWidget {
  final String name, value;
  const Pair(this.name, this.value, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      children: [
        Note(name),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

class Flag extends StatelessWidget {
  final String text;
  final Color? color;
  const Flag(this.text, {super.key, this.color});
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.colors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: c,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: .35,
        ),
      ),
    );
  }
}

class Orb extends StatefulWidget {
  final Color color;
  final double? phase;
  final double size;
  const Orb({super.key, required this.color, this.phase, this.size = 260});
  @override
  State<Orb> createState() => _OrbState();
}

class _OrbState extends State<Orb> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.stop();
    } else if (!controller.isAnimating) {
      controller.repeat();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final angle = controller.value * math.pi * 2;
            return CustomPaint(
              painter: _Waves(
                widget.color,
                context.dark,
                angle,
                reduced
                    ? 0.82
                    : widget.phase == null
                    ? 0.84 + .045 * math.sin(2 * angle)
                    : .59 + .37 * widget.phase!,
              ),
            );
          },
        ),
      ),
    );
  }
}

// Elliptical contours describe a gently rotating, folded halo.
class _Waves extends CustomPainter {
  final Color hue;
  final double angle, scale;
  final bool dark;
  _Waves(this.hue, this.dark, this.angle, this.scale);
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas.translate(center.dx, center.dy);
    final p = Paint()..isAntiAlias = true;
    p.shader = ui.Gradient.radial(Offset.zero, r, [
      hue.withValues(alpha: dark ? 0.21 : .15),
      hue.withValues(alpha: 0),
    ]);
    canvas.drawCircle(Offset.zero, r, p);
    canvas.scale(scale);
    p.shader = null;
    p.style = PaintingStyle.stroke;
    p.strokeWidth = .75;
    for (var i = 0; i < 3; i++) {
      p.color = hue.withValues(alpha: .16 - i * .04);
      canvas.drawCircle(Offset.zero, r * (.87 + .07 * i), p);
    }
    for (int i = 0; i < 54; i++) {
      final f = i / 53, shift = f * math.pi * 2;
      p.strokeWidth = r / 165;
      final col = Color.lerp(
        hue,
        dark ? const Color(0xffa9a8ff) : const Color(0xff674fc2),
        .45 + .4 * math.cos(shift + angle),
      )!;
      p.color = col.withValues(alpha: .28 + .23 * math.sin(math.pi * f));
      final path = Path();
      for (int k = 0; k <= 120; k++) {
        final t = math.pi * k / 60;
        final wave =
            .083 * math.sin(3 * t + angle + shift) +
            .05 * math.cos(2 * t - angle + shift);
        final rad =
            r *
            (.62 + .107 * math.cos(shift + t) + wave + .07 * math.sin(shift));
        final dx = rad * math.cos(t), dy = rad * math.sin(t);
        if (k == 0) {
          path.moveTo(dx, dy);
        } else {
          path.lineTo(dx, dy);
        }
      }
      canvas.drawPath(path..close(), p);
    }
    p.style = PaintingStyle.fill;
    p.shader = ui.Gradient.radial(Offset(-r * .09, -r * .13), r * .52, [
      hue.withValues(alpha: .35),
      hue.withValues(alpha: 0),
    ]);
    canvas.drawCircle(Offset.zero, r * .56, p);
    p.shader = null;
    p.color = dark ? const Color(0xffe0faff) : hue;
    p.style = PaintingStyle.stroke;
    p.strokeWidth = r * .026;
    p.strokeCap = StrokeCap.round;
    canvas.scale(r / 100);
    canvas.drawPath(
      Path()
        ..moveTo(-22, 6)
        ..cubicTo(-11, 6, -12, -17, 0, -17)
        ..cubicTo(12, -17, 11, 6, 22, 6)
        ..moveTo(-12, 15)
        ..quadraticBezierTo(0, 5, 12, 15),
      p,
    );
    p.style = PaintingStyle.fill;
    p.color = hue;
    canvas.drawCircle(
      Offset(87 * math.cos(angle), 87 * math.sin(angle)),
      2.1,
      p,
    );
  }

  @override
  bool shouldRepaint(_Waves old) =>
      angle != old.angle ||
      hue != old.hue ||
      scale != old.scale ||
      dark != old.dark;
}
