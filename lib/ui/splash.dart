import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Анимированный вход «Давление»: стелька из точек загорается волной
/// от пятки к носку, затем собирается в точечную S из иконки и надпись.
/// Длится ~1,9 с, после чего вызывает [onDone].
class SplashAnimation extends StatefulWidget {
  const SplashAnimation({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<SplashAnimation> createState() => _SplashAnimationState();
}

class _SplashAnimationState extends State<SplashAnimation> with SingleTickerProviderStateMixin {
  static const _total = 2.0; // секунды, с короткой паузой на финальном кадре
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_total * 1000).round()),
  )
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    })
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Material(
      color: p.bg,
      child: LayoutBuilder(builder: (context, box) {
        // Макет нарисован для экрана 390×844; масштабируем по ширине.
        final k = math.min(box.maxWidth / 390, 1.3);
        return AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value * _total;
            final w = _seg(t, 1.35, .5, Curves.easeOutCubic);
            return Stack(children: [
              Positioned.fill(
                child: CustomPaint(painter: _SplashPainter(t: t, k: k, dark: p.dark)),
              ),
              Align(
                alignment: Alignment.center,
                child: Transform.translate(
                  offset: Offset(0, (77 + 14 * (1 - w)) * k),
                  child: Opacity(
                    opacity: w,
                    child: Text(
                      'SMART INSOLE',
                      style: p.n(26 * k, w: FontWeight.w900).copyWith(letterSpacing: (14 - 11 * w) * k),
                    ),
                  ),
                ),
              ),
            ]);
          },
        );
      }),
    );
  }
}

/// Доля прохождения отрезка [start, start+dur] с кривой.
double _seg(double t, double start, double dur, Curve curve) =>
    curve.transform(((t - start) / dur).clamp(0.0, 1.0));

class _SplashPainter extends CustomPainter {
  _SplashPainter({required this.t, required this.k, required this.dark});
  final double t, k;
  final bool dark;

  // Точки стельки в единицах 120×120: x, y, давление 0..1.
  static const _sole = <double>[
51.5,19,0.51, 56.5,19,0.38, 61.5,19,0.15, 66.5,19,0.03, 44,24,0.34, 49,24,0.69,
54,24,0.73, 59,24,0.39, 64,24,0.11, 69,24,0.02, 41.5,29,0.24, 46.5,29,0.54,
51.5,29,0.73, 56.5,29,0.55, 61.5,29,0.24, 66.5,29,0.08, 71.5,29,0.04, 76.5,29,0.03,
44,34,0.48, 49,34,0.70, 54,34,0.65, 59,34,0.41, 64,34,0.23, 69,34,0.18,
74,34,0.14, 41.5,39,0.48, 46.5,39,0.78, 51.5,39,0.86, 56.5,39,0.67, 61.5,39,0.46,
66.5,39,0.42, 71.5,39,0.42, 76.5,39,0.29, 44,44,0.66, 49,44,0.87, 54,44,0.81,
59,44,0.61, 64,44,0.57, 69,44,0.65, 74,44,0.58, 46.5,49,0.56, 51.5,49,0.62,
56.5,49,0.51, 61.5,49,0.45, 66.5,49,0.56, 71.5,49,0.61, 76.5,49,0.44, 44,54,0.22,
49,54,0.29, 54,54,0.28, 59,54,0.23, 64,54,0.27, 69,54,0.34, 74,54,0.31,
46.5,59,0.09, 51.5,59,0.10, 56.5,59,0.08, 61.5,59,0.08, 66.5,59,0.11, 71.5,59,0.13,
49,64,0.03, 54,64,0.03, 59,64,0.03, 64,64,0.05, 69,64,0.07, 51.5,69,0.04,
56.5,69,0.06, 61.5,69,0.08, 66.5,69,0.12, 49,74,0.09, 54,74,0.14, 59,74,0.19,
64,74,0.24, 69,74,0.29, 46.5,79,0.18, 51.5,79,0.30, 56.5,79,0.39, 61.5,79,0.43,
66.5,79,0.45, 49,84,0.46, 54,84,0.66, 59,84,0.72, 64,84,0.66, 69,84,0.55,
46.5,89,0.48, 51.5,89,0.79, 56.5,89,0.97, 61.5,89,0.90, 66.5,89,0.68, 49,94,0.66,
54,94,0.93, 59,94,0.97, 64,94,0.76, 69,94,0.47, 46.5,99,0.37, 51.5,99,0.61,
56.5,99,0.74, 61.5,99,0.66, 66.5,99,0.44, 54,104,0.39, 59,104,0.40
  ];
  static const _s = ['01110', '10001', '10000', '01110', '00001', '10001', '01110'];

  static const _lime = Color(0xFFE6FF8A);
  static const _limeLight = Color(0xFF6FCB34);
  static const _ink = Color(0xFF121214);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    // В макете центр экрана y=422; S стоит на y=372, стелька на y=410.
    Offset at(double x, double y) => c + Offset((x - 195) * k, (y - 422) * k);
    final paint = Paint()..isAntiAlias = true;

    final hot = dark ? _lime : _limeLight;
    final base = dark ? const Color(0x33FFFFFF) : const Color(0x29121214);
    final off = dark ? const Color(0x29FFFFFF) : const Color(0x24121214);
    final on = dark ? _lime : _ink;

    // 1. Стелька и волна давления
    final out = _seg(t, .95, .3, Curves.easeIn);
    if (out < 1) {
      final pivot = at(195, 372);
      canvas.save();
      canvas.translate(pivot.dx, pivot.dy);
      canvas.scale(1 - .65 * out);
      canvas.translate(-pivot.dx, -pivot.dy);
      final groupA = 1 - out;
      for (int i = 0; i < _sole.length; i += 3) {
        final x = _sole[i], y = _sole[i + 1], pr = _sole[i + 2];
        final o = at(195 + (x - 60) * 2.7, 410 + (y - 60) * 2.7);
        paint.color = base.withValues(alpha: base.a * groupA);
        canvas.drawCircle(o, 2 * k, paint);

        final d = .08 + (106 - y) / 92 * .55;
        final u = ((t - d) / .55).clamp(0.0, 1.0);
        if (u <= 0) continue;
        final fo = math.max(.08, pr), fs = .4 + .6 * pr;
        double sc, op;
        if (u < .35) {
          final v = Curves.easeOut.transform(u / .35);
          sc = .3 + v; op = v;
        } else {
          final v = Curves.easeOut.transform((u - .35) / .65);
          sc = 1.3 + (fs - 1.3) * v; op = 1 + (fo - 1) * v;
        }
        paint.color = hot.withValues(alpha: op * groupA);
        canvas.drawCircle(o, (5 + 7 * pr) / 2 * sc * k, paint);
      }
      canvas.restore();
    }

    // 2. Точечная S из иконки
    for (int r = 0; r < 7; r++) {
      for (int col = 0; col < 5; col++) {
        final lit = _s[r][col] == '1';
        final d = 1.05 + (r - 3).abs() * .03 + (col - 2).abs() * .02;
        final u = ((t - d) / .38).clamp(0.0, 1.0);
        if (u <= 0) continue;
        final sc = Curves.easeOutBack.transform(u);
        final violet = r == 6 && col == 3;
        final color = lit ? (violet ? Palette.violet : on) : off;
        paint.color = color.withValues(alpha: color.a * u);
        final o = at(195 + (col - 2) * 15.0, 372 + (r - 3) * 15.0);
        canvas.drawCircle(o, (lit ? 5.75 : 2) * sc * k, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SplashPainter old) => old.t != t || old.k != k || old.dark != dark;
}
