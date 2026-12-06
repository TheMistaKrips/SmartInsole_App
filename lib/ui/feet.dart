import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'theme.dart';

/// Геометрия стопы в системе координат 100×250 (правая стопа; левая — зеркально).
class FootGeometry {
  static const double w = 100, h = 250, spacing = 4.4, sigma = 13;

  static const sensorsRight = <Offset>[
    Offset(31, 26),
    Offset(24, 66),
    Offset(44, 60),
    Offset(64, 62),
    Offset(80, 72),
    Offset(72, 138),
    Offset(38, 212),
    Offset(62, 212),
  ];

  static const toes = <(double, double, double)>[
    (31, 24, 11),
    (51, 19, 7),
    (64, 22, 6.2),
    (75, 29, 5.6),
    (84, 38, 5),
  ];

  static Offset sensor(Side s, int i) {
    final p = sensorsRight[i];
    return s == Side.right ? p : Offset(w - p.dx, p.dy);
  }

  static final Path _sole = Path()
    ..moveTo(48, 246)
    ..cubicTo(30, 246, 24, 232, 24, 210)
    ..cubicTo(24, 184, 30, 166, 28, 142)
    ..cubicTo(26, 118, 14, 100, 15, 76)
    ..cubicTo(16, 52, 32, 40, 52, 40)
    ..cubicTo(72, 40, 88, 50, 88, 74)
    ..cubicTo(88, 100, 76, 118, 74, 142)
    ..cubicTo(72, 166, 78, 186, 76, 212)
    ..cubicTo(74, 234, 66, 246, 48, 246)
    ..close();

  static List<Offset>? _dots;

  /// Точки матрицы для правой стопы.
  static List<Offset> get dotsRight {
    if (_dots != null) return _dots!;
    final out = <Offset>[];
    for (double y = spacing / 2; y < h; y += spacing) {
      final odd = ((y / spacing).floor()).isOdd;
      for (double x = spacing / 2 + (odd ? spacing / 2 : 0); x < w; x += spacing) {
        final p = Offset(x, y);
        bool inside = _sole.contains(p);
        if (!inside) {
          for (final (cx, cy, r) in toes) {
            if ((p - Offset(cx, cy)).distance <= r - .4) {
              inside = true;
              break;
            }
          }
        }
        if (inside) out.add(p);
      }
    }
    return _dots = out;
  }
}

/// Пара стоп из светящихся точек. Тап по стопе — волна и появление датчиков,
/// тап по датчику — переход к подробностям.
class FeetView extends StatefulWidget {
  const FeetView({
    super.key,
    this.heatLeft,
    this.heatRight,
    this.onSensorTap,
    this.onDoubleTap,
    this.highlight,
    this.showCop = true,
    this.alwaysShowSensors = false,
    this.height = 300,
    this.repaint,
  });

  final List<double>? heatLeft, heatRight;
  final void Function(Side side, int index)? onSensorTap;

  /// Двойной тап по стопе (например, развернуть карту на весь экран).
  final VoidCallback? onDoubleTap;
  final (Side, int)? highlight;
  final bool showCop;
  final bool alwaysShowSensors;
  final double height;

  /// Источник перерисовки (например, тик Live-движка), чтобы не пересобирать дерево.
  final Listenable? repaint;

  @override
  State<FeetView> createState() => _FeetViewState();
}

class _FeetViewState extends State<FeetView> with TickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    reverseDuration: const Duration(milliseconds: 380),
  );
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))
    ..repeat();
  Offset _origin = Offset.zero;
  Offset? _dtPos;
  final _cop = <Side, Offset>{};

  @override
  void initState() {
    super.initState();
    if (widget.alwaysShowSensors) _reveal.value = 1;
  }

  @override
  void dispose() {
    _reveal.dispose();
    _pulse.dispose();
    super.dispose();
  }

  _FeetLayout _layout(Size s) => _FeetLayout(s);

  void _onTap(TapUpDetails d, Size size) {
    final lay = _layout(size);
    if (_reveal.value > .6) {
      // Попали в датчик?
      for (final side in Side.values) {
        for (int i = 0; i < 8; i++) {
          final c = lay.toScreen(side, FootGeometry.sensor(side, i));
          if ((c - d.localPosition).distance < math.max(12, lay.scale * 11)) {
            AppScope.read(context).haptic(true);
            widget.onSensorTap?.call(side, i);
            return;
          }
        }
      }
      if (!widget.alwaysShowSensors) _reveal.reverse();
      return;
    }
    if (lay.hitFoot(d.localPosition) != null) {
      _origin = d.localPosition;
      AppScope.read(context).haptic(true);
      _reveal.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final anim = AppScope.of(context).animations;
    if (!anim && _pulse.isAnimating) _pulse.stop();
    if (anim && !_pulse.isAnimating) _pulse.repeat();
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(builder: (context, c) {
        final size = Size(c.maxWidth, widget.height);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _onTap(d, size),
          onDoubleTapDown: widget.onDoubleTap == null ? null : (d) => _dtPos = d.localPosition,
          onDoubleTap: widget.onDoubleTap == null
              ? null
              : () {
                  if (_dtPos != null && _layout(size).hitFoot(_dtPos!) == null) return;
                  AppScope.read(context).haptic(true);
                  widget.onDoubleTap!();
                },
          child: RepaintBoundary(
            child: CustomPaint(
              size: size,
              painter: _FeetPainter(
                state: this,
                palette: p,
                repaint: Listenable.merge([_reveal, _pulse, if (widget.repaint != null) widget.repaint!]),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _FeetLayout {
  _FeetLayout(this.size) {
    const gap = 16.0;
    final scaleH = (size.height - 18) / FootGeometry.h;
    final scaleW = (size.width - gap) / (2 * FootGeometry.w);
    scale = math.min(scaleH, scaleW);
    final fw = FootGeometry.w * scale;
    final total = fw * 2 + gap;
    final x0 = (size.width - total) / 2;
    final y0 = (size.height - 18 - FootGeometry.h * scale) / 2;
    origin = {Side.left: Offset(x0, y0), Side.right: Offset(x0 + fw + gap, y0)};
  }
  final Size size;
  late final double scale;
  late final Map<Side, Offset> origin;

  Offset toScreen(Side s, Offset vb) => origin[s]! + vb * scale;

  Side? hitFoot(Offset p) {
    for (final s in Side.values) {
      final r = origin[s]! & Size(FootGeometry.w * scale, FootGeometry.h * scale);
      if (r.contains(p)) return s;
    }
    return null;
  }
}

class _FeetPainter extends CustomPainter {
  _FeetPainter({required this.state, required this.palette, required Listenable repaint}) : super(repaint: repaint);
  final _FeetViewState state;
  final Palette palette;

  static const _bins = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final w = state.widget;
    final lay = _FeetLayout(size);
    final reveal = state._reveal.value;
    final pulse = state._pulse.value;
    final dotsR = FootGeometry.dotsRight;
    const sig2 = 2 * FootGeometry.sigma * FootGeometry.sigma;
    const dotColor = Colors.white;

    for (final side in Side.values) {
      final heat = side == Side.left ? w.heatLeft : w.heatRight;
      final buckets = List.generate(_bins, (_) => <Offset>[]);
      final hot = <Offset>[];
      final sensors = List.generate(8, (i) => FootGeometry.sensor(side, i));
      for (final d0 in dotsR) {
        final d = side == Side.right ? d0 : Offset(FootGeometry.w - d0.dx, d0.dy);
        double h = 0;
        if (heat != null) {
          for (int i = 0; i < 8 && i < heat.length; i++) {
            if (heat[i] <= 0.01) continue;
            final dd = (d - sensors[i]).distanceSquared;
            h += heat[i] * math.exp(-dd / sig2);
          }
        }
        h = h.clamp(0.0, 1.0);
        final sp = lay.toScreen(side, d);
        if (h > .72) {
          hot.add(sp);
        } else {
          buckets[math.min(_bins - 1, (h / .72 * _bins).floor())].add(sp);
        }
      }
      final base = lay.scale * 1.25;
      for (int b = 0; b < _bins; b++) {
        if (buckets[b].isEmpty) continue;
        final f = b / (_bins - 1);
        final paint = Paint()
          ..color = dotColor.withValues(alpha: .26 + .6 * f)
          ..strokeWidth = base * (1 + 1.1 * f)
          ..strokeCap = StrokeCap.round;
        canvas.drawPoints(ui.PointMode.points, buckets[b], paint);
      }
      if (hot.isNotEmpty) {
        final breathe = .5 + .5 * math.sin(pulse * 2 * math.pi);
        final glow = Paint()
          ..color = Palette.lime.withValues(alpha: .22 + .12 * breathe)
          ..strokeWidth = base * (3.4 + .6 * breathe)
          ..strokeCap = StrokeCap.round;
        canvas.drawPoints(ui.PointMode.points, hot, glow);
        final core = Paint()
          ..color = Palette.lime
          ..strokeWidth = base * (2.2 + .25 * breathe)
          ..strokeCap = StrokeCap.round;
        canvas.drawPoints(ui.PointMode.points, hot, core);
      }

      // Центр давления
      if (w.showCop && heat != null) {
        double sx = 0, sy = 0, sw = 0;
        for (int i = 0; i < 8 && i < heat.length; i++) {
          final wt = heat[i] * heat[i];
          sx += sensors[i].dx * wt;
          sy += sensors[i].dy * wt;
          sw += wt;
        }
        if (sw > .02) {
          final target = Offset(sx / sw, sy / sw);
          final prev = state._cop[side] ?? target;
          final cur = Offset.lerp(prev, target, .25)!;
          state._cop[side] = cur;
          final c = lay.toScreen(side, cur);
          canvas.drawCircle(c, 9, Paint()..color = Palette.violet.withValues(alpha: .25));
          canvas.drawCircle(c, 5, Paint()..color = Palette.violet);
          canvas.drawCircle(c, 5, Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6);
        }
      }

      // Подпись стороны
      final tp = TextPainter(
        text: TextSpan(text: side.short, style: palette.t(12, c: Colors.white.withValues(alpha: .45), w: FontWeight.w800)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, lay.toScreen(side, const Offset(50, 250)) + Offset(-tp.width / 2, 2));
    }

    // Волна и датчики
    if (reveal > 0) {
      final maxR = size.longestSide * .9;
      if (!w.alwaysShowSensors && state._reveal.status != AnimationStatus.reverse) {
        for (int k = 0; k < 2; k++) {
          final t = ((reveal - k * .12) / .75).clamp(0.0, 1.0);
          if (t <= 0 || t >= 1) continue;
          final e = Curves.easeOutCubic.transform(t);
          canvas.drawCircle(
            state._origin,
            maxR * e,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5 * (1 - t) + .5
              ..color = (k == 0 ? Palette.lime : Colors.white).withValues(alpha: (1 - t) * .9),
          );
        }
      }
      for (final side in Side.values) {
        for (int i = 0; i < 8; i++) {
          final c = lay.toScreen(side, FootGeometry.sensor(side, i));
          final dist = (c - state._origin).distance / maxR;
          final delay = w.alwaysShowSensors ? 0.0 : dist * .55;
          final t = ((reveal - delay) / .45).clamp(0.0, 1.0);
          if (t <= 0) continue;
          final s = state._reveal.status == AnimationStatus.reverse ? t : Curves.elasticOut.transform(t);
          final hl = w.highlight != null && w.highlight!.$1 == side && w.highlight!.$2 == i;
          final r = (lay.scale * 7.2).clamp(5.5, 8.5) * s * (hl ? 1.25 : 1);
          // Кольцо вокруг датчика
          canvas.drawCircle(
            c,
            r + 4 + 3 * (1 - t),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = (hl ? Palette.lime : Colors.white).withValues(alpha: .55 * t),
          );
          canvas.drawCircle(c, r, Paint()..color = hl ? Palette.lime : Palette.ch(i));
          canvas.drawCircle(c, r, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = Colors.white.withValues(alpha: .9));
          if (s > .5) {
            final tp = TextPainter(
              text: TextSpan(
                text: '${i + 1}',
                style: palette.t(9.5 * s.clamp(0, 1.1), c: hl ? const Color(0xFF121214) : Colors.white, w: FontWeight.w800, ls: 0),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_FeetPainter old) => true;
}

/// Подложка для стоп в стиле макета: фиолетовое стекло с тёплым светом сверху.
class FeetPanel extends StatelessWidget {
  const FeetPanel({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(12, 16, 12, 12), this.radius = 30});
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final br = BorderRadius.circular(radius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [BoxShadow(color: const Color(0xFF5B3FE6).withValues(alpha: p.dark ? .25 : .28), blurRadius: 40, offset: const Offset(0, 16))],
      ),
      child: ClipRRect(
        borderRadius: br,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: br,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: p.dark
                  ? const [Color(0xFF2B2250), Color(0xFF15112B)]
                  : const [Color(0xFFB7A2C9), Color(0xFF7A68D6)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: p.dark ? .14 : .55)),
          ),
          child: Stack(children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -1),
                    radius: .9,
                    colors: [const Color(0xFFFFBE78).withValues(alpha: p.dark ? .16 : .45), const Color(0x00FFBE78)],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, 1.1),
                    radius: 1.0,
                    colors: [const Color(0xFF9678FF).withValues(alpha: p.dark ? .35 : .6), const Color(0x009678FF)],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [const Color(0xFF241A50).withValues(alpha: .08), const Color(0xFF1C1440).withValues(alpha: p.dark ? .5 : .42)],
                  ),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ]),
        ),
      ),
    );
  }
}
