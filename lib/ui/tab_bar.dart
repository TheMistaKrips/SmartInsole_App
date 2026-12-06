import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'liquid_glass.dart';
import 'theme.dart';

class TabItem {
  const TabItem(this.icon, this.label);
  final IconData icon;
  final String label;
}

/// Непрерывная позиция меню: 0..n-1, дробная во время перехода/перетаскивания.
class TabPosition extends ValueNotifier<double> {
  TabPosition(super.value);
}

/// Нижнее стеклянное меню с «жидкой» каплей.
/// Каплю можно нажать и тащить пальцем: экраны плавно перетекают следом.
/// На отпускании — пружина к ближайшей вкладке. При быстром движении капля
/// вытягивается и образует перешеек (metaball), затем пружинно собирается.
class LiquidTabBar extends StatefulWidget {
  const LiquidTabBar({super.key, required this.items, required this.position, required this.onChanged});
  final List<TabItem> items;
  final TabPosition position;
  final ValueChanged<int> onChanged;

  @override
  State<LiquidTabBar> createState() => LiquidTabBarState();
}

class LiquidTabBarState extends State<LiquidTabBar> with TickerProviderStateMixin {
  static const double _h = 64, _pad = 6, _wi = 56, _wa = 118;

  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: widget.position.value)
    ..addListener(_onTick);
  late final AnimationController _lift = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  // Сглаженная скорость в «вкладках в секунду» — от неё зависит растяжение капли.
  double _vel = 0;
  double _lastV = 0;
  Duration? _lastT;
  int _lastDetent = 0;
  bool _dragging = false;

  late final Ticker _velTicker = createTicker(_trackVelocity)..start();

  @override
  void initState() {
    super.initState();
    _lastV = _c.value;
    _lastDetent = _c.value.round();
  }

  void _trackVelocity(Duration t) {
    final v = _c.value;
    if (_lastT != null) {
      final dt = (t - _lastT!).inMicroseconds / 1e6;
      if (dt > 0) {
        final inst = (v - _lastV) / dt;
        _vel += (inst - _vel) * math.min(1, dt * 18);
      }
    }
    _lastT = t;
    _lastV = v;
    if (!_c.isAnimating && !_dragging && _vel.abs() > .001) {
      _vel *= .8;
      setState(() {});
    } else if (_vel.abs() <= .001 && !_c.isAnimating && !_dragging) {
      _vel = 0;
    }
  }

  void _onTick() {
    widget.position.value = _c.value;
    final d = _c.value.round().clamp(0, widget.items.length - 1);
    if (d != _lastDetent) {
      _lastDetent = d;
      if (_dragging) AppScope.read(context).haptic();
    }
  }

  @override
  void dispose() {
    _velTicker.dispose();
    _c.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _springTo(int i, {double velocity = 0}) {
    final anim = AppScope.read(context).animations;
    if (!anim) {
      _c.value = i.toDouble();
      widget.onChanged(i);
      return;
    }
    _c.animateWith(
      SpringSimulation(const SpringDescription(mass: 1, stiffness: 260, damping: 27), _c.value, i.toDouble(), velocity),
    );
    widget.onChanged(i);
  }

  /// Перейти на вкладку программно.
  void animateTo(int i) {
    if (_c.value.round() == i && !_c.isAnimating) return;
    _springTo(i, velocity: _vel);
  }

  void _tap(int i) {
    AppScope.read(context).haptic();
    _springTo(i, velocity: _vel);
  }

  double get _slot => (_wa + _wi) / 2;

  void _dragStart(DragStartDetails d) {
    _dragging = true;
    _c.stop();
    _lift.forward();
  }

  void _dragUpdate(DragUpdateDetails d) {
    final n = widget.items.length;
    var v = _c.value + d.delta.dx / _slot;
    // Резиновые края
    if (v < 0) v = _c.value + d.delta.dx / _slot * .35;
    if (v > n - 1) v = _c.value + d.delta.dx / _slot * .35;
    _c.value = v.clamp(-.4, n - .6);
  }

  void _dragEnd(DragEndDetails d) {
    _dragging = false;
    _lift.reverse();
    final v = d.velocity.pixelsPerSecond.dx / _slot;
    final target = (_c.value + v * .12).round().clamp(0, widget.items.length - 1);
    _springTo(target, velocity: v);
  }

  List<Rect> _layout(double p) {
    final out = <Rect>[];
    double x = _pad;
    for (int i = 0; i < widget.items.length; i++) {
      final a = (1 - (p - i).abs()).clamp(0.0, 1.0);
      final w = _wi + (_wa - _wi) * Curves.easeInOut.transform(a);
      out.add(Rect.fromLTWH(x, _pad, w, _h - _pad * 2));
      x += w;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final n = widget.items.length;
    final totalW = _pad * 2 + _wa + _wi * (n - 1);
    return Center(
      child: SizedBox(
        width: totalW,
        height: _h,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _dragStart,
          onHorizontalDragUpdate: _dragUpdate,
          onHorizontalDragEnd: _dragEnd,
          onTapDown: (_) => _lift.forward(),
          onTapCancel: () => _lift.reverse(),
          onTapUp: (d) {
            _lift.reverse();
            final rects = _layout(_c.value);
            for (int i = 0; i < rects.length; i++) {
              if (d.localPosition.dx >= rects[i].left && d.localPosition.dx < rects[i].right) {
                if (i != _c.value.round() || _c.isAnimating) _tap(i);
                return;
              }
            }
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_h / 2),
              boxShadow: [BoxShadow(color: p.shadow, blurRadius: 24, offset: const Offset(0, 10))],
            ),
            child: LiquidGlass(
              radius: _h / 2,
              blur: 3,
              refraction: 16,
              bezel: 16,
              child: AnimatedBuilder(
                animation: Listenable.merge([_c, _lift]),
                builder: (context, _) {
                  final pos = _c.value;
                  final rects = _layout(pos.clamp(0.0, n - 1.0));
                  // Центр капли — между центрами соседних вкладок
                  final pc = pos.clamp(0.0, n - 1.0);
                  final i0 = pc.floor().clamp(0, n - 1), i1 = (i0 + 1).clamp(0, n - 1);
                  final f = pc - i0;
                  var cx = rects[i0].center.dx + (rects[i1].center.dx - rects[i0].center.dx) * f;
                  // Резиновый выход за края
                  if (pos < 0) cx += pos * _slot * .5;
                  if (pos > n - 1) cx += (pos - (n - 1)) * _slot * .5;
                  final lift = Curves.easeOut.transform(_lift.value);
                  final lens = _DropPainter.lensRect(cx, _wa, _h - _pad * 2, _h, lift);
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _DropPainter(
                            cx: cx,
                            width: _wa,
                            height: _h - _pad * 2,
                            vel: _vel * _slot,
                            lift: _lift.value,
                            p: p,
                          ),
                        ),
                      ),
                      // При нажатии/перетаскивании капля превращается в прозрачную
                      // стеклянную линзу, которая преломляет иконки под собой.
                      if (lift > .02)
                        Positioned.fromRect(
                          rect: lens,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: lift.clamp(0.0, 1.0),
                              child: LiquidGlass(
                                radius: lens.height / 2,
                                blur: 0,
                                refraction: 14,
                                bezel: 14,
                                dispersion: .9,
                                tint: p.dark ? const Color(0x14FFFFFF) : const Color(0x0DFFFFFF),
                                fallbackBlur: 2,
                                // Вложенный фильтр фона в Impeller берёт другую систему координат
                                shader: false,
                                brightness: p.dark ? 0 : .04,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                      for (int i = 0; i < n; i++)
                        Positioned.fromRect(
                          rect: rects[i],
                          child: IgnorePointer(
                            child: _TabContent(
                              item: widget.items[i],
                              activeness: (1 - (pos - i).abs()).clamp(0.0, 1.0),
                              lift: lift,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabContent extends StatelessWidget {
  const _TabContent({required this.item, required this.activeness, this.lift = 0});
  final TabItem item;
  final double activeness, lift;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final a = Curves.easeInOut.transform(activeness);
    // На прозрачной линзе текст тёмный (светлый в тёмной теме), как в iOS
    final col = Color.lerp(p.text2, Color.lerp(p.pillText, p.text, lift)!, a)!;
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(item.icon, size: 22, color: col),
          if (a > .02)
            ClipRect(
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: a,
                child: Opacity(
                  opacity: a,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 7),
                    child: Text(
                      item.label,
                      maxLines: 1,
                      softWrap: false,
                      style: p.t(13.5, c: col, w: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Капля: капсула, которая при движении вытягивается в сторону движения
/// и сужается посередине. Форма строится гладкими кубическими кривыми,
/// без переключения между разными фигурами — поэтому нет рывков.
class _DropPainter extends CustomPainter {
  _DropPainter({
    required this.cx,
    required this.width,
    required this.height,
    required this.vel,
    required this.lift,
    required this.p,
  });
  final double cx, width, height, vel, lift;
  final Palette p;

  /// Прямоугольник капли: при нажатии она растёт и выходит почти на всю высоту меню.
  static Rect lensRect(double cx, double width, double height, double barH, double lift) {
    final w = width * (1 + lift * .16);
    final h = math.min(barH - 2, height * (1 + lift * .22));
    return Rect.fromCenter(center: Offset(cx, barH / 2), width: w, height: h);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final speed = vel.abs();
    final stretch = (speed * .045).clamp(0.0, 38.0); // px
    final dir = vel >= 0 ? 1.0 : -1.0;
    final base = lensRect(cx, width, height, size.height, lift);
    final h = base.height - stretch * .14;
    final cy = size.height / 2;
    var l = base.left;
    var r = base.right;
    // Передний край вытягивается, задний чуть поджимается
    if (dir > 0) {
      r += stretch;
      l += stretch * .3;
    } else {
      l -= stretch;
      r -= stretch * .3;
    }
    final rad = h / 2;
    if (r - l < h) r = l + h;
    final neck = stretch * .22;

    final path = Path();
    final top = cy - rad, bot = cy + rad;
    final x0 = l + rad, x1 = r - rad;
    final span = x1 - x0;
    path.moveTo(x0, bot);
    path.arcToPoint(Offset(x0, top), radius: Radius.circular(rad));
    path.cubicTo(x0 + span * .33, top + neck, x0 + span * .67, top + neck, x1, top);
    path.arcToPoint(Offset(x1, bot), radius: Radius.circular(rad));
    path.cubicTo(x0 + span * .67, bot - neck, x0 + span * .33, bot - neck, x0, bot);
    path.close();

    final bounds = Rect.fromLTRB(l, top, r, bot);
    // При нажатии тёмная капля тает — остаётся стеклянная линза поверх
    canvas.saveLayer(null, Paint()..color = Colors.black.withValues(alpha: 1 - .88 * lift));
    // Мягкая тень
    canvas.drawPath(
      path.shift(const Offset(0, 4)),
      Paint()
        ..color = Colors.black.withValues(alpha: (p.dark ? .45 : .32) * (1 - lift))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    // Заливка с градиентом
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: p.dark ? const [Color(0xFFFFFFFF), Color(0xFFD2D2DA)] : const [Color(0xFF45454E), Color(0xFF0E0E11)],
        ).createShader(bounds),
    );
    // Цветной отблеск снизу (стекло преломляет фон)
    canvas.save();
    canvas.clipPath(path);
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 1.6),
          radius: 1.2,
          colors: [
            Palette.violet.withValues(alpha: p.dark ? .18 : .45),
            Palette.violet.withValues(alpha: 0),
          ],
        ).createShader(bounds),
    );
    // Блик сверху
    canvas.drawRect(
      Rect.fromLTRB(l, top, r, cy),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: p.dark ? .6 : .22),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTRB(l, top, r, cy)),
    );
    canvas.restore();
    canvas.restore();
    // Тонкая светлая кромка — чёткий гладкий край
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: p.dark ? .7 : .16),
    );
  }

  @override
  bool shouldRepaint(_DropPainter o) => o.cx != cx || o.vel != vel || o.lift != lift || o.p != p || o.width != width;
}
