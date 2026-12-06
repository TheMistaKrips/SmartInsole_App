import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import '../core/app_state.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';
import 'calendar.dart';
import 'session.dart';

const cardGradients = <List<Color>>[
  [Color(0xFF7B61FF), Color(0xFF5AC8FA)],
  [Color(0xFFE6FF8A), Color(0xFF8BE04E)],
  [Color(0xFFFFB88A), Color(0xFFFF7A6B)],
  [Color(0xFF2A2A2E), Color(0xFF141416)],
  [Color(0xFFA78BFA), Color(0xFFFFB88A)],
];

bool cardIsLight(int i) => i % cardGradients.length == 1;

/// История: стопка карточек сессий. Прокрутка с лёгкой вибрацией на каждой карточке,
/// тап — карточка пружинно раскрывается в анализ сессии, остальные уезжают вниз.
/// Закрыть — смахнуть вниз.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> with TickerProviderStateMixin {
  static const double _cardH = 196, _step = 96, _headerH = 188;

  late final AnimationController _scroll = AnimationController.unbounded(vsync: this);
  late final AnimationController _open = AnimationController.unbounded(vsync: this);
  int? _openIndex;
  double _drag = 0;
  int _lastDetent = 0;
  double _maxScroll = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final v = _scroll.value;
    if (v < -60 || v > _maxScroll + 60) _scroll.stop();
    final detent = (v / _step).round();
    if (detent != _lastDetent) {
      _lastDetent = detent;
      if (v >= 0 && v <= _maxScroll) AppScope.read(context).haptic();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _open.dispose();
    super.dispose();
  }

  void _setScroll(double v) {
    // Резиновые края
    if (v < 0) v = v * .4;
    if (v > _maxScroll) v = _maxScroll + (v - _maxScroll) * .4;
    _scroll.value = v;
  }

  void _settle(double velocity) {
    final v = _scroll.value;
    if (v < 0 || v > _maxScroll) {
      _scroll.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 200, damping: 24), v, v < 0 ? 0 : _maxScroll, velocity));
      return;
    }
    final sim = FrictionSimulation(.08, v, velocity);
    // Доводим до ближайшей карточки
    final end = (sim.finalX / _step).round() * _step;
    _scroll.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 90, damping: 18), v,
        end.clamp(0, _maxScroll).toDouble(), velocity));
  }

  void _openCard(int i) {
    AppScope.read(context).haptic(true);
    setState(() {
      _openIndex = i;
      _drag = 0;
    });
    final anim = AppScope.read(context).animations;
    if (!anim) {
      _open.value = 1;
      return;
    }
    _open.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 170, damping: 21), _open.value, 1, 0));
  }

  void _close() {
    AppScope.read(context).haptic();
    final anim = AppScope.read(context).animations;
    if (!anim) {
      _open.value = 0;
      setState(() => _openIndex = null);
      return;
    }
    _open
        .animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 190, damping: 24), _open.value, 0, 0))
        .whenComplete(() {
      if (mounted && _open.value < .02) setState(() => _openIndex = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = context.pal;
    final sessions = app.sortedSessions;
    final totalSteps = sessions.fold<int>(0, (a, s) => a + s.stats.steps);
    final totalTime = sessions.fold<double>(0, (a, s) => a + s.stats.duration);
    final top = MediaQuery.paddingOf(context).top;
    _maxScroll = math.max(0, (sessions.length - 1) * _step);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: LayoutBuilder(builder: (context, c) {
          final h = c.maxHeight, w = c.maxWidth;
          return AnimatedBuilder(
            animation: Listenable.merge([_scroll, _open]),
            builder: (context, _) {
              final t = _open.value;
              final tc = t.clamp(0.0, 1.0);
              final stackTop = top + _headerH;
              final children = <Widget>[
                // Заголовок и сводка
                Positioned(
                  left: 20,
                  right: 20,
                  top: top + 8 - 30 * tc,
                  child: Opacity(
                    opacity: (1 - tc * 1.6).clamp(0.0, 1.0),
                    child: IgnorePointer(
                      ignoring: _openIndex != null,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text('История', style: p.t(34, w: FontWeight.w800, ls: -1.2))),
                          GlassIconButton(icon: Icons.calendar_month_rounded, onTap: () => pushScreen(context, const CalendarScreen())),
                        ]),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(child: StatTile(label: 'Сессий', value: '${sessions.length}')),
                          const SizedBox(width: 10),
                          Expanded(child: StatTile(label: 'Шагов', value: '$totalSteps', accent: Palette.violet)),
                          const SizedBox(width: 10),
                          Expanded(child: StatTile(label: 'Время', value: fmtDuration(totalTime), accent: Palette.limeDeep)),
                        ]),
                      ]),
                    ),
                  ),
                ),
              ];

              if (sessions.isEmpty) {
                children.add(Positioned(
                  left: 20,
                  right: 20,
                  top: stackTop + 10,
                  child: Glass(child: Text('Пока нет сессий. Запишите прогулку в Live или импортируйте CSV.', style: p.t(14, c: p.text2))),
                ));
              }

              // Карточки: сначала нижние, чтобы верхние перекрывали
              final order = List.generate(sessions.length, (i) => i);
              if (_openIndex != null) {
                order.remove(_openIndex);
                order.add(_openIndex!);
              }
              final s = _scroll.value;
              for (final i in order) {
                final y = i * _step - s; // позиция в стопке относительно её верха
                double cy = y, scale = 1, opacity = 1;
                if (y < 0) {
                  // Ушедшие наверх карточки поджимаются под верх
                  final depth = -y / _step;
                  cy = -math.min(14.0, depth * 7);
                  scale = 1 - math.min(.12, depth * .04);
                  opacity = (1 - (depth - 1.6)).clamp(0.0, 1.0);
                }
                var rect = Rect.fromLTWH(20, stackTop + cy, w - 40, _cardH);
                if (_openIndex != null) {
                  if (i == _openIndex) {
                    final target = Rect.fromLTWH(10, top + 6, w - 20, h - top - 6);
                    rect = Rect.lerp(rect, target, t)!.translate(0, math.max(0, _drag));
                    scale = scale + (1 - scale) * tc;
                    opacity = 1;
                  } else {
                    rect = rect.translate(0, (h + 100) * tc * (1 + (i - _openIndex!).abs() * .08));
                    opacity *= (1 - tc).clamp(0.0, 1.0);
                  }
                }
                if (rect.top > h + 20) continue;
                children.add(Positioned.fromRect(
                  rect: rect,
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.topCenter,
                      child: _SessionCard(
                        session: sessions[i],
                        index: i,
                        open: i == _openIndex ? tc : 0,
                        onTap: _openIndex == null ? () => _openCard(i) : null,
                        onClose: _close,
                        onDragUpdate: (dy) => setState(() => _drag = math.max(0, _drag + dy)),
                        onDragEnd: (v) {
                          if (_drag > 110 || v > 700) {
                            _close();
                          }
                          setState(() => _drag = 0);
                        },
                      ),
                    ),
                  ),
                ));
              }

              return Listener(
                onPointerSignal: (e) {
                  if (_openIndex == null && e is PointerScrollEvent) {
                    _scroll.stop();
                    _setScroll(_scroll.value + e.scrollDelta.dy);
                    _settle(0);
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: _openIndex == null ? (_) => _scroll.stop() : null,
                  onVerticalDragUpdate: _openIndex == null ? (d) => _setScroll(_scroll.value - d.delta.dy) : null,
                  onVerticalDragEnd: _openIndex == null ? (d) => _settle(-d.velocity.pixelsPerSecond.dy) : null,
                  child: Stack(clipBehavior: Clip.none, children: children),
                ),
              );
            },
          );
        }),
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.index,
    required this.open,
    required this.onTap,
    required this.onClose,
    required this.onDragUpdate,
    required this.onDragEnd,
  });
  final SessionData session;
  final int index;
  final double open;
  final VoidCallback? onTap;
  final VoidCallback onClose;
  final ValueChanged<double> onDragUpdate;
  final ValueChanged<double> onDragEnd;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final g = cardGradients[index % cardGradients.length];
    final light = cardIsLight(index);
    final fg = light ? const Color(0xFF121214) : Colors.white;
    final st = session.stats;
    final src = switch (session.source) {
      SessionSource.team => 'Запись команды',
      SessionSource.imported => 'Импорт CSV',
      SessionSource.recorded => 'Запись Live',
    };

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: fg.withValues(alpha: .16), borderRadius: BorderRadius.circular(10)),
            child: Text(src, style: p.t(11, c: fg, w: FontWeight.w800)),
          ),
          const Spacer(),
          if (open > .3)
            Opacity(
              opacity: ((open - .3) / .7).clamp(0.0, 1.0),
              child: GestureDetector(
                onTap: onClose,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: fg.withValues(alpha: .2)),
                  child: Icon(Icons.close_rounded, color: fg, size: 20),
                ),
              ),
            )
          else
            Text(fmtDate(session.date), style: p.t(12, c: fg.withValues(alpha: .8))),
        ]),
        const SizedBox(height: 12),
        Text(session.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(21, c: fg, w: FontWeight.w800, ls: -.6)),
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${st.steps}', style: p.n(44, c: fg)),
          const SizedBox(width: 6),
          Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('шагов', style: p.t(13, c: fg.withValues(alpha: .8)))),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('${fmtDuration(st.duration)} · ${st.cadence > 0 ? st.cadence.round() : '—'} ш/мин',
                style: p.t(12.5, c: fg.withValues(alpha: .85))),
          ),
        ]),
        const SizedBox(height: 10),
        _MiniSteps(session: session, color: fg),
      ]),
    );

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30 - 4 * open),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: g),
          boxShadow: [BoxShadow(color: g.last.withValues(alpha: .35), blurRadius: 30, offset: const Offset(0, 14))],
          border: Border.all(color: Colors.white.withValues(alpha: .35)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          // Блик
          Positioned(
            right: -40,
            top: -60,
            child: Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [Colors.white.withValues(alpha: .35), Colors.white.withValues(alpha: 0)]),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: open > .9 ? (d) => onDragUpdate(d.delta.dy) : null,
              onVerticalDragEnd: open > .9 ? (d) => onDragEnd(d.velocity.pixelsPerSecond.dy) : null,
              child: header,
            ),
          ),
          if (open > .9)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 7),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: fg.withValues(alpha: .4), borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
          if (open > 0)
            Positioned.fill(
              top: 178,
              child: Opacity(
                opacity: ((open - .35) / .65).clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: p.bg.withValues(alpha: .94),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  ),
                  child: open > .5
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
                          physics: const BouncingScrollPhysics(),
                          children: [SessionBody(session: session, onClose: onClose)],
                        )
                      : const SizedBox(),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Мини-полоса шагов на карточке.
class _MiniSteps extends StatelessWidget {
  const _MiniSteps({required this.session, required this.color});
  final SessionData session;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 26,
      child: CustomPaint(size: Size.infinite, painter: _MiniStepsPainter(session, color)),
    );
  }
}

class _MiniStepsPainter extends CustomPainter {
  _MiniStepsPainter(this.s, this.c);
  final SessionData s;
  final Color c;
  @override
  void paint(Canvas canvas, Size size) {
    final d = math.max(s.duration, .1);
    for (int lane = 0; lane < 2; lane++) {
      final steps = s.steps(lane == 0 ? Side.left : Side.right);
      final y = lane * 14.0;
      canvas.drawRRect(RRect.fromLTRBR(0, y, size.width, y + 10, const Radius.circular(5)), Paint()..color = c.withValues(alpha: .14));
      for (final st in steps) {
        canvas.drawRRect(
          RRect.fromLTRBR(st.tOn / d * size.width, y, math.max(st.tOff / d * size.width, st.tOn / d * size.width + 3), y + 10,
              const Radius.circular(5)),
          Paint()..color = c.withValues(alpha: lane == 0 ? .9 : .6),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_MiniStepsPainter o) => o.s != s || o.c != c;
}
