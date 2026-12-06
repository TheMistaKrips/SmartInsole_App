import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'theme.dart';

/// Ряд из массивов (для огибающей/порога, посчитанных офлайн).
class ListSeries extends SeriesView {
  ListSeries(this.time, this.cols);
  final Float64List time;
  final List<List<double>> cols;
  @override
  int get length => time.length;
  @override
  int get channels => cols.length;
  @override
  double t(int i) => time[i];
  @override
  double v(int ch, int i) => cols[ch][i];
}

/// Линия на графике.
class ChartLine {
  const ChartLine(this.src, this.ch, this.color, {this.width = 1.6, this.fill = false, this.dashed = false});
  final SeriesView src;
  final int ch;
  final Color color;
  final double width;
  final bool fill;
  final bool dashed;
}

/// Видимое окно по времени.
class ChartViewport extends ChangeNotifier {
  ChartViewport({required this.minT, required this.maxT, double? t0, double? t1})
      : t0 = t0 ?? minT,
        t1 = t1 ?? maxT;
  double minT, maxT, t0, t1;
  double get span => t1 - t0;
  double get fullSpan => math.max(1e-3, maxT - minT);

  void set(double a, double b) {
    var s = (b - a).clamp(0.4, fullSpan);
    var na = a;
    if (na < minT) na = minT;
    if (na + s > maxT) na = maxT - s;
    t0 = na;
    t1 = na + s;
    notifyListeners();
  }

  void pan(double dt) => set(t0 + dt, t1 + dt);
  void zoom(double factor, double focus) {
    final s = (span / factor).clamp(0.4, fullSpan);
    final k = (focus - t0) / span;
    set(focus - k * s, focus - k * s + s);
  }

  void reset() => set(minT, maxT);
}

/// Отрисовка многоканального графика.
class SignalPainter extends CustomPainter {
  SignalPainter({
    required this.lines,
    required this.t0,
    required this.t1,
    required this.palette,
    this.steps = const [],
    this.symmetric = true,
    this.cursor,
    this.fixedMax,
    this.grid = true,
    this.stepLabels = false,
    super.repaint,
  });

  final List<ChartLine> lines;
  final double t0, t1;
  final Palette palette;
  final List<StepEvent> steps;
  final bool symmetric;
  final double? cursor;
  final double? fixedMax;
  final bool grid;
  final bool stepLabels;

  @override
  void paint(Canvas canvas, Size size) {
    _paintWith(canvas, size, t0, t1);
  }

  void _paintWith(Canvas canvas, Size size, double a, double b) {
    final span = math.max(1e-6, b - a);
    double x(double t) => (t - a) / span * size.width;

    // Сетка
    if (grid) {
      final gp = Paint()
        ..color = palette.grid
        ..strokeWidth = 1;
      for (int i = 1; i < 4; i++) {
        final y = size.height * i / 4;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gp);
      }
      final stepT = _niceStep(span / 5);
      for (double t = (a / stepT).ceil() * stepT; t < b; t += stepT) {
        canvas.drawLine(Offset(x(t), 0), Offset(x(t), size.height), gp);
        final tp = TextPainter(
          text: TextSpan(text: _fmtT(t, stepT), style: palette.t(9.5, c: palette.text3, w: FontWeight.w600)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x(t) + 3, size.height - tp.height - 1));
      }
    }

    // Фазы опоры
    for (final s in steps) {
      if (s.tOff < a || s.tOn > b) continue;
      final r = Rect.fromLTRB(x(s.tOn), 0, x(s.tOff), size.height);
      canvas.drawRect(r, Paint()..color = Palette.violet.withValues(alpha: palette.dark ? .16 : .10));
      canvas.drawLine(r.topLeft, r.bottomLeft, Paint()
        ..color = Palette.violet.withValues(alpha: .55)
        ..strokeWidth = 1.2);
      if (stepLabels && r.width > 2) {
        final tp = TextPainter(
          text: TextSpan(text: '${s.id}', style: palette.t(9.5, c: Palette.violet, w: FontWeight.w800)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(r.left + 3, 3));
      }
    }

    // Диапазон по Y
    double mx = fixedMax ?? 0;
    if (fixedMax == null) {
      for (final l in lines) {
        final src = l.src;
        if (src.length == 0) continue;
        final i0 = math.max(0, src.indexAt(a) - 1), i1 = math.min(src.length - 1, src.indexAt(b) + 1);
        final stride = math.max(1, (i1 - i0) ~/ 800);
        for (int i = i0; i <= i1; i += stride) {
          final v = src.v(l.ch, i).abs();
          if (v > mx) mx = v;
        }
      }
      mx = math.max(mx * 1.12, 20);
    }
    double y(double v) => symmetric ? size.height / 2 - v / mx * size.height / 2 : size.height - v / mx * size.height * .92;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final l in lines) {
      final src = l.src;
      if (src.length < 2) continue;
      final i0 = math.max(0, src.indexAt(a) - 1), i1 = math.min(src.length - 1, src.indexAt(b) + 1);
      if (i1 <= i0) continue;
      final path = Path();
      final perPx = (i1 - i0) / math.max(1, size.width);
      if (perPx <= 2) {
        path.moveTo(x(src.t(i0)), y(src.v(l.ch, i0)));
        for (int i = i0 + 1; i <= i1; i++) {
          path.lineTo(x(src.t(i)), y(src.v(l.ch, i)));
        }
      } else {
        // Мин/макс на пиксель
        bool started = false;
        void emit(int px, double lo, double hi) {
          if (!started) {
            path.moveTo(px.toDouble(), y(lo));
            started = true;
          } else {
            path.lineTo(px.toDouble(), y(lo));
          }
          path.lineTo(px.toDouble(), y(hi));
        }

        int px = x(src.t(i0)).floor();
        double mn = src.v(l.ch, i0), mxv = mn;
        for (int i = i0 + 1; i <= i1; i++) {
          final xi = x(src.t(i)).floor();
          final v = src.v(l.ch, i);
          if (xi != px) {
            emit(px, mn, mxv);
            px = xi;
            mn = v;
            mxv = v;
          } else {
            if (v < mn) mn = v;
            if (v > mxv) mxv = v;
          }
        }
        emit(px, mn, mxv);
      }
      if (l.fill) {
        final fp = Path.from(path)
          ..lineTo(x(src.t(i1)), size.height)
          ..lineTo(x(src.t(i0)), size.height)
          ..close();
        canvas.drawPath(
          fp,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [l.color.withValues(alpha: .35), l.color.withValues(alpha: .02)],
            ).createShader(Offset.zero & size),
        );
      }
      final paint = Paint()
        ..color = l.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = l.width
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      if (l.dashed) {
        for (final m in path.computeMetrics()) {
          for (double d = 0; d < m.length; d += 9) {
            canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), paint);
          }
        }
      } else {
        canvas.drawPath(path, paint);
      }
    }
    canvas.restore();

    if (cursor != null && cursor! >= a && cursor! <= b) {
      final cx = x(cursor!);
      canvas.drawLine(Offset(cx, 0), Offset(cx, size.height), Paint()
        ..color = palette.text
        ..strokeWidth = 1.5);
    }
  }

  static double _niceStep(double raw) {
    const steps = [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 30.0, 60.0];
    for (final s in steps) {
      if (s >= raw) return s;
    }
    return 120;
  }

  static String _fmtT(double t, double step) {
    if (step < 1) return '${t.toStringAsFixed(1)}с';
    final s = t.round();
    if (s >= 60) return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    return '$sс';
  }

  @override
  bool shouldRepaint(SignalPainter o) => true;
}

/// Live-график: окно последних [window] секунд, перерисовка по тику.
class LiveChart extends StatelessWidget {
  const LiveChart({
    super.key,
    required this.lines,
    required this.tick,
    this.window = 6,
    this.height = 180,
    this.stepsOf,
    this.symmetric = true,
    this.stepLabels = false,
  });
  final List<ChartLine> lines;
  final ValueListenable<int> tick;
  final double window;
  final double height;
  final List<StepEvent> Function()? stepsOf;
  final bool symmetric;
  final bool stepLabels;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: height,
      child: RepaintBoundary(
        child: ValueListenableBuilder<int>(
          valueListenable: tick,
          builder: (_, _, _) {
            double end = 0;
            for (final l in lines) {
              if (l.src.length > 0) end = math.max(end, l.src.tEnd);
            }
            return CustomPaint(
              size: Size.infinite,
              painter: SignalPainter(
                lines: lines,
                t0: end - window,
                t1: end,
                palette: p,
                steps: stepsOf?.call() ?? const [],
                symmetric: symmetric,
                stepLabels: stepLabels,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Интерактивный график записи: свайп с инерцией, щипок — масштаб, двойной тап — вся запись.
class InteractiveChart extends StatefulWidget {
  const InteractiveChart({
    super.key,
    required this.lines,
    required this.viewport,
    this.height = 220,
    this.steps = const [],
    this.symmetric = true,
    this.cursor,
    this.stepLabels = true,
  });
  final List<ChartLine> lines;
  final ChartViewport viewport;
  final double height;
  final List<StepEvent> steps;
  final bool symmetric;
  final ValueListenable<double>? cursor;
  final bool stepLabels;

  @override
  State<InteractiveChart> createState() => _InteractiveChartState();
}

class _InteractiveChartState extends State<InteractiveChart> with SingleTickerProviderStateMixin {
  late final AnimationController _fling = AnimationController.unbounded(vsync: this);
  double _lastFling = 0;
  double _startSpan = 1, _startT0 = 0, _focusT = 0;
  double _width = 1;
  int _pointers = 0;

  @override
  void initState() {
    super.initState();
    _fling.addListener(() {
      final v = _fling.value;
      final dx = v - _lastFling;
      _lastFling = v;
      final before = widget.viewport.t0;
      widget.viewport.pan(-dx / _width * widget.viewport.span);
      if (widget.viewport.t0 == before && dx.abs() > 0) _fling.stop();
    });
  }

  @override
  void dispose() {
    _fling.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final vp = widget.viewport;
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(builder: (context, c) {
        _width = c.maxWidth;
        return Listener(
          onPointerDown: (_) => _pointers++,
          onPointerUp: (_) => _pointers = math.max(0, _pointers - 1),
          onPointerCancel: (_) => _pointers = math.max(0, _pointers - 1),
          onPointerSignal: (e) {
            // Колесо мыши/тачпад — масштаб (удобно в Chrome)
            if (e is PointerScrollEvent) {
              final f = math.exp(-e.scrollDelta.dy / 300);
              vp.zoom(f, vp.t0 + e.localPosition.dx / _width * vp.span);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: () {
              AppScope.read(context).haptic(true);
              _animateTo(vp.minT, vp.maxT);
            },
            onScaleStart: (d) {
              _fling.stop();
              _startSpan = vp.span;
              _startT0 = vp.t0;
              _focusT = vp.t0 + d.localFocalPoint.dx / _width * vp.span;
            },
            onScaleUpdate: (d) {
              if (d.pointerCount >= 2 || _pointers >= 2) {
                final s = (_startSpan / math.max(d.horizontalScale, 0.05)).clamp(0.4, vp.fullSpan);
                final k = (_focusT - _startT0) / _startSpan;
                final a = _focusT - k * s - d.focalPointDelta.dx / _width * s;
                vp.set(a, a + s);
                _startT0 = vp.t0;
                _startSpan = vp.span;
                _focusT = vp.t0 + d.localFocalPoint.dx / _width * vp.span;
                _startSpan = s;
              } else {
                vp.pan(-d.focalPointDelta.dx / _width * vp.span);
              }
            },
            onScaleEnd: (d) {
              final v = d.velocity.pixelsPerSecond.dx;
              if (v.abs() > 80 && d.pointerCount <= 1) {
                _lastFling = 0;
                _fling.value = 0;
                _fling.animateWith(FrictionSimulation(0.12, 0, v));
              }
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: Listenable.merge([vp, if (widget.cursor != null) widget.cursor!]),
                  builder: (_, _) => CustomPaint(
                    size: Size.infinite,
                    painter: SignalPainter(
                      lines: widget.lines,
                      t0: vp.t0,
                      t1: vp.t1,
                      palette: p,
                      steps: widget.steps,
                      symmetric: widget.symmetric,
                      cursor: widget.cursor?.value,
                      stepLabels: widget.stepLabels,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  void _animateTo(double a, double b) {
    final vp = widget.viewport;
    final a0 = vp.t0, b0 = vp.t1;
    final ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 480));
    final c = CurvedAnimation(parent: ctl, curve: Curves.easeOutCubic);
    c.addListener(() => vp.set(a0 + (a - a0) * c.value, b0 + (b - b0) * c.value));
    ctl.forward().whenComplete(ctl.dispose);
  }
}

/// Мини-карта всей записи с рамкой текущего окна (рамку можно таскать).
class Minimap extends StatelessWidget {
  const Minimap({super.key, required this.envelope, required this.viewport, this.steps = const [], this.height = 46});
  final List<double> envelope;
  final ChartViewport viewport;
  final List<StepEvent> steps;
  final double height;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: height,
      child: LayoutBuilder(builder: (context, c) {
        void jump(double dx) {
          final t = viewport.minT + dx / c.maxWidth * viewport.fullSpan;
          viewport.set(t - viewport.span / 2, t + viewport.span / 2);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => jump(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => jump(d.localPosition.dx),
          child: AnimatedBuilder(
            animation: viewport,
            builder: (_, _) => CustomPaint(
              size: Size.infinite,
              painter: _MinimapPainter(envelope, viewport, steps, p),
            ),
          ),
        );
      }),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter(this.env, this.vp, this.steps, this.p);
  final List<double> env;
  final ChartViewport vp;
  final List<StepEvent> steps;
  final Palette p;

  @override
  void paint(Canvas canvas, Size s) {
    final r = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(12));
    canvas.drawRRect(r, Paint()..color = p.track);
    double x(double t) => (t - vp.minT) / vp.fullSpan * s.width;
    for (final st in steps) {
      canvas.drawRect(Rect.fromLTRB(x(st.tOn), s.height - 5, math.max(x(st.tOff), x(st.tOn) + 1.5), s.height - 2),
          Paint()..color = Palette.violet.withValues(alpha: .7));
    }
    if (env.isNotEmpty) {
      final path = Path()..moveTo(0, s.height - 6);
      for (int i = 0; i < env.length; i++) {
        path.lineTo(i / (env.length - 1) * s.width, s.height - 6 - env[i] * (s.height - 12));
      }
      path
        ..lineTo(s.width, s.height - 6)
        ..close();
      canvas.drawPath(path, Paint()..color = p.text.withValues(alpha: .28));
    }
    final win = Rect.fromLTRB(x(vp.t0), 0, x(vp.t1), s.height);
    final dim = Paint()..color = p.bg.withValues(alpha: .55);
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawRect(Rect.fromLTRB(0, 0, win.left, s.height), dim);
    canvas.drawRect(Rect.fromLTRB(win.right, 0, s.width, s.height), dim);
    canvas.restore();
    canvas.drawRRect(
      RRect.fromRectAndRadius(win.deflate(1), const Radius.circular(10)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = p.dark ? Palette.lime : p.text,
    );
  }

  @override
  bool shouldRepaint(_MinimapPainter o) => true;
}

/// Степограмма: дорожки левой и правой ноги с барами фаз опоры.
class StepogramPainter extends CustomPainter {
  StepogramPainter({
    required this.left,
    required this.right,
    required this.t0,
    required this.t1,
    required this.p,
    this.labelsLeft,
    this.labelsRight,
    this.cursor,
  });
  final List<StepEvent> left, right;
  final List<StepEvent>? labelsLeft, labelsRight;
  final double t0, t1;
  final Palette p;
  final double? cursor;

  @override
  void paint(Canvas canvas, Size s) {
    final span = math.max(1e-6, t1 - t0);
    double x(double t) => 26 + (t - t0) / span * (s.width - 26);
    final laneH = (s.height - 8) / 2;
    for (int lane = 0; lane < 2; lane++) {
      final top = 4 + lane * laneH;
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(26, top + 3, s.width - 26, laneH - 6), const Radius.circular(9));
      canvas.drawRRect(r, Paint()..color = p.track);
      final tp = TextPainter(
        text: TextSpan(text: lane == 0 ? 'Л' : 'П', style: p.t(12, c: p.text2, w: FontWeight.w800)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(6, top + laneH / 2 - tp.height / 2));
      final labs = lane == 0 ? labelsLeft : labelsRight;
      if (labs != null) {
        for (final st in labs) {
          if (st.tOff < t0 || st.tOn > t1) continue;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTRB(x(st.tOn), top + laneH - 9, math.max(x(st.tOff), x(st.tOn) + 2), top + laneH - 5),
                const Radius.circular(2)),
            Paint()..color = p.text.withValues(alpha: .35),
          );
        }
      }
      final steps = lane == 0 ? left : right;
      final col = lane == 0 ? Palette.violet : (p.dark ? Palette.lime : Palette.limeDeep);
      canvas.save();
      canvas.clipRRect(r);
      for (final st in steps) {
        if (st.tOff < t0 || st.tOn > t1) continue;
        final rect = Rect.fromLTRB(x(st.tOn), top + 7, math.max(x(st.tOff), x(st.tOn) + 3), top + laneH - 11);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(6)),
          Paint()
            ..shader = LinearGradient(colors: [col, Color.lerp(col, Colors.white, .35)!]).createShader(rect),
        );
        if (rect.width > 16) {
          final tp = TextPainter(
            text: TextSpan(text: '${st.id}', style: p.t(9.5, c: lane == 0 ? Colors.white : const Color(0xFF121214), w: FontWeight.w800)),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(rect.left + 4, rect.center.dy - tp.height / 2));
        }
      }
      canvas.restore();
    }
    if (cursor != null && cursor! >= t0 && cursor! <= t1) {
      canvas.drawLine(Offset(x(cursor!), 0), Offset(x(cursor!), s.height), Paint()
        ..color = p.text
        ..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(StepogramPainter o) => true;
}

/// Мини-график (спарклайн) одного канала.
class SparkPainter extends CustomPainter {
  SparkPainter(this.src, this.ch, this.color, this.t0, this.t1, this.p);
  final SeriesView src;
  final int ch;
  final Color color;
  final double t0, t1;
  final Palette p;
  @override
  void paint(Canvas canvas, Size s) {
    SignalPainter(lines: [ChartLine(src, ch, color, width: 1.4, fill: false)], t0: t0, t1: t1, palette: p, grid: false)
        .paint(canvas, s);
  }

  @override
  bool shouldRepaint(SparkPainter o) => true;
}
