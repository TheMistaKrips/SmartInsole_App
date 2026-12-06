import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import '../core/app_state.dart';
import '../core/live_engine.dart';
import '../core/models.dart';
import '../ui/charts.dart';
import '../ui/common.dart';
import '../ui/feet.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';
import 'connect.dart';
import 'details.dart';
import 'device.dart';
import 'session.dart';

/// Снимок Live-буферов в сессию для подробного просмотра (зум, свайп, таблица шагов).
SessionData? liveSnapshot(AppState s) {
  final l = s.engine.snapshot(Side.left), r = s.engine.snapshot(Side.right);
  if (l == null && r == null) return null;
  return SessionData(
    id: 'snap',
    title: 'Снимок Live',
    date: DateTime.now(),
    source: SessionSource.recorded,
    left: l,
    right: r,
  )..analyze(s.params);
}

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, this.onOpenHistory});
  final VoidCallback? onOpenHistory;
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  int _view = 0;
  Side _side = Side.right;
  final Set<int> _channels = {0, 2, 5, 6};

  void _openSnapshot(void Function(SessionData) open) {
    final snap = liveSnapshot(AppScope.read(context));
    if (snap == null) return;
    open(snap);
  }

  Future<void> _toggleRecord() async {
    final s = AppScope.read(context);
    final eng = s.engine;
    if (!eng.recording) {
      eng.startRecording();
      s.haptic(true);
      return;
    }
    final recs = eng.stopRecording();
    s.haptic(true);
    final sess = await s.addRecorded(recs);
    if (!mounted) return;
    if (sess == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Запись слишком короткая'),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    pushScreen(context, SessionScreen(session: sess));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final eng = s.engine;
    return ListenableBuilder(
      listenable: eng,
      builder: (context, _) {
        final active = eng.isActive && eng.feet.isNotEmpty;
        if (!eng.feet.containsKey(_side) && eng.feet.isNotEmpty) _side = eng.feet.keys.first;
        return SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                children: [
                  _Header(eng: eng, view: _view),
                  const SizedBox(height: 14),
                  if (!active) _EmptyLive(onDemo: s.startDemo) else ...[
                    Segmented(items: const ['Карта', 'Сигналы'], index: _view, onChanged: (i) => setState(() => _view = i)),
                    const SizedBox(height: 14),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 420),
                      switchInCurve: Curves.easeOutCubic,
                      transitionBuilder: (c, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(position: Tween(begin: const Offset(0, .03), end: Offset.zero).animate(a), child: c),
                      ),
                      child: _view == 0 ? _mapView(context, eng) : _signalsView(context, eng, p),
                    ),
                    const SizedBox(height: 14),
                    _RecordButton(eng: eng, onTap: _toggleRecord),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openFullMap(LiveEngine eng) {
    Navigator.of(context).push(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 560),
      reverseTransitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, _, _) => _FullFeetScreen(
        onSensorTap: (side, i) => _openSnapshot((snap) {
          if (snap.rec(side) == null) return;
          pushScreen(context, SensorScreen(session: snap, side: side, channel: i));
        }),
      ),
      // Сам блок разворачивается через Hero, здесь только уход экрана
      // при открытии датчика поверх карты.
      transitionsBuilder: (_, a, sa, child) => screenTransition(kAlwaysCompleteAnimation, sa, child),
    ));
  }

  Widget _mapView(BuildContext context, LiveEngine eng) {
    final p = context.pal;
    const white = Colors.white;
    void openSensor(Side side, int i) => _openSnapshot((snap) {
          if (snap.rec(side) == null) return;
          pushScreen(context, SensorScreen(session: snap, side: side, channel: i));
        });

    return Column(key: const ValueKey('map'), children: [
      _PinchToOpen(
        onOpen: () => _openFullMap(eng),
        child: Hero(
          tag: _feetHeroTag,
          flightShuttleBuilder: _feetShuttle,
          child: FeetPanel(
            padding: EdgeInsets.zero,
            child: SizedBox(
              height: 380,
              child: Stack(children: [
                const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _CrosshairPainter()))),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 16,
                  child: Text('ТАП — ДАТЧИКИ · ДВОЙНОЙ ТАП — ВЕСЬ ЭКРАН',
                      textAlign: TextAlign.center, style: p.t(10.5, c: white.withValues(alpha: .8), w: FontWeight.w800, ls: 1.1)),
                ),
                Positioned.fill(
                  top: 40,
                  bottom: 64,
                  child: FeetView(
                    height: 276,
                    heatLeft: eng.feet[Side.left]?.heat,
                    heatRight: eng.feet[Side.right]?.heat,
                    repaint: eng.frame,
                    onSensorTap: openSensor,
                    onDoubleTap: () => _openFullMap(eng),
                  ),
                ),
                Positioned(left: 20, right: 20, bottom: 14, child: _BalanceRow(eng: eng)),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      ValueListenableBuilder<int>(
        valueListenable: eng.slow,
        builder: (context, _, _) => Row(children: [
          Expanded(
            child: StatTile(
              label: 'Шаги',
              value: '${eng.totalSteps}',
              accent: Palette.violet,
              onTap: () => _openSnapshot((snap) => pushScreen(context, StepsScreen(session: snap))),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: StatTile(label: 'Каденс', value: eng.cadence > 0 ? eng.cadence.round().toString() : '—', unit: '/мин', accent: Palette.limeDeep)),
          const SizedBox(width: 10),
          Expanded(child: StatTile(label: 'Опора', value: eng.stance > 0 ? eng.stance.toStringAsFixed(2) : '—', unit: 'с', accent: Palette.amber)),
        ]),
      ),
    ]);
  }

  Widget _signalsView(BuildContext context, LiveEngine eng, Palette p) {
    final f = eng.feet[_side];
    if (f == null) return const SizedBox();
    final lines = [
      for (final c in _channels.where((c) => c < f.channels)) ChartLine(f.ring, c, Palette.ch(c), width: 1.7),
    ];
    return Column(key: const ValueKey('sig'), children: [
      Row(children: [
        for (final side in Side.values)
          if (eng.feet.containsKey(side))
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChipPill(label: side.title, selected: _side == side, onTap: () => setState(() => _side = side)),
            ),
        const Spacer(),
        Text('${f.rate.toStringAsFixed(0)} Гц', style: p.n(16, c: p.text2)),
      ]),
      const SizedBox(height: 12),
      Pressable(
        scale: .985,
        onTap: () => _openSnapshot((snap) => pushScreen(context, SensorsScreen(session: snap, side: _side))),
        child: Glass(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('Датчики', style: p.t(16, w: FontWeight.w800)),
              const Spacer(),
              Text('подробнее', style: p.t(12, c: p.text3)),
              Icon(Icons.chevron_right_rounded, color: p.text3, size: 18),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (int c = 0; c < f.channels && c < 8; c++)
                ChipPill(
                  label: 'Д${c + 1}',
                  color: Palette.ch(c),
                  selected: _channels.contains(c),
                  onTap: () => setState(() {
                    if (_channels.contains(c)) {
                      if (_channels.length > 1) _channels.remove(c);
                    } else {
                      _channels.add(c);
                    }
                  }),
                ),
            ]),
            const SizedBox(height: 10),
            LiveChart(lines: lines, tick: eng.frame, window: 6, height: 190),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Pressable(
        scale: .985,
        onTap: () => _openSnapshot((snap) => pushScreen(context, StepsScreen(session: snap, side: _side))),
        child: Glass(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('Степограмма', style: p.t(16, w: FontWeight.w800)),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: p.track, borderRadius: BorderRadius.circular(8)),
                child: Text(AppScope.of(context).adaptive ? 'адаптивный порог' : 'постоянный порог',
                    style: p.t(11, c: p.text2, w: FontWeight.w700)),
              ),
              const Spacer(),
              Icon(Icons.chevron_right_rounded, color: p.text3, size: 18),
            ]),
            const SizedBox(height: 10),
            LiveChart(
              lines: [
                ChartLine(f.envRing, 0, Palette.violet, width: 2, fill: true),
                ChartLine(f.envRing, 1, p.text, width: 1.3, dashed: true),
              ],
              tick: eng.frame,
              window: 8,
              height: 150,
              symmetric: false,
              stepLabels: true,
              stepsOf: () => f.steps,
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.eng, required this.view});
  final LiveEngine eng;
  final int view;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final status = switch (eng.source) {
      LiveSource.demo => 'ДЕМО',
      LiveSource.replay => 'ПОВТОР',
      LiveSource.ble => 'LIVE',
      LiveSource.none => 'НЕТ СВЯЗИ',
    };
    final (light, bold) = view == 0 ? ('Баланс ', 'давления') : ('Сигналы ', 'датчиков');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        // Чип статуса / записи
        Glass(
          radius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          tint: eng.recording ? Palette.lime.withValues(alpha: .55) : null,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (eng.isActive) const _LiveDot() else Icon(Icons.circle, size: 9, color: p.text3),
            const SizedBox(width: 8),
            if (eng.recording)
              ValueListenableBuilder<int>(
                valueListenable: eng.slow,
                builder: (_, _, _) => Text('REC ${fmtDuration(eng.recordElapsed.inMilliseconds / 1000)}',
                    style: p.t(12, w: FontWeight.w800, c: p.dark ? p.text : const Color(0xFF121214))),
              )
            else
              Text(status, style: p.t(12, w: FontWeight.w800)),
          ]),
        ),
        const Spacer(),
        for (final side in Side.values)
          Padding(padding: const EdgeInsets.only(left: 8), child: _InsoleChip(side: side, eng: eng)),
      ]),
      const SizedBox(height: 16),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: Text.rich(
          key: ValueKey(view),
          TextSpan(children: [
            TextSpan(text: light, style: p.t(32, w: FontWeight.w300, ls: -1.2)),
            TextSpan(text: bold, style: p.t(32, w: FontWeight.w800, ls: -1.2)),
          ]),
        ),
      ),
      if (eng.replayTitle != null)
        Text(eng.replayTitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(13, c: p.text2, w: FontWeight.w500)),
    ]);
  }
}

class _InsoleChip extends StatelessWidget {
  const _InsoleChip({required this.side, required this.eng});
  final Side side;
  final LiveEngine eng;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final link = eng.links[side];
    final on = eng.feet.containsKey(side);
    final bat = link?.battery?.percent;
    return Pressable(
      onTap: () => pushScreen(context, link != null ? DeviceScreen(side: side) : const ConnectScreen()),
      child: Glass(
        radius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: on ? p.accent : p.text3),
          ),
          const SizedBox(width: 6),
          Text(side.short, style: p.t(13, w: FontWeight.w800)),
          if (bat != null) ...[const SizedBox(width: 6), Text('$bat%', style: p.t(11.5, c: p.text2))],
        ]),
      ),
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Размер точки фиксирован (10×10): волна только рисуется поверх через
    // Transform и не меняет раскладку, поэтому интерфейс под ней не прыгает.
    return SizedBox(
      width: 10,
      height: 10,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Transform.scale(
            scale: 1 + 1.4 * _c.value,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Palette.coral.withValues(alpha: (1 - _c.value) * .5)),
            ),
          ),
        ),
        Container(width: 10, height: 10, decoration: const BoxDecoration(shape: BoxShape.circle, color: Palette.coral)),
      ]),
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.eng, required this.onTap});
  final LiveEngine eng;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    if (!eng.recording) {
      return PillButton(label: 'Начать запись', icon: Icons.fiber_manual_record_rounded, expand: true, onTap: onTap);
    }
    return ValueListenableBuilder<int>(
      valueListenable: eng.frame,
      builder: (context, _, _) => PillButton(
        label: 'Остановить · ${fmtDuration(eng.recordElapsed.inMilliseconds / 1000)}',
        icon: Icons.stop_rounded,
        expand: true,
        accent: Palette.coral,
        onTap: onTap,
      ),
    );
  }
}

class _EmptyLive extends StatelessWidget {
  const _EmptyLive({required this.onDemo});
  final VoidCallback onDemo;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(children: [
      FeetPanel(child: FeetView(height: 300, onSensorTap: (_, _) {})),
      const SizedBox(height: 16),
      Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Нет потока данных', style: p.t(18, w: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('Подключите стельки по Bluetooth или включите демо: запись команды проиграется как живой поток.',
              style: p.t(13.5, c: p.text2, w: FontWeight.w500, h: 1.35)),
          const SizedBox(height: 14),
          PillButton(label: 'Подключить стельки', icon: Icons.bluetooth_rounded, expand: true, onTap: () => pushScreen(context, const ConnectScreen())),
          const SizedBox(height: 8),
          PillButton(label: 'Демо-режим', icon: Icons.play_arrow_rounded, expand: true, light: true, onTap: onDemo),
        ]),
      ),
    ]);
  }
}

class _CrosshairPainter extends CustomPainter {
  const _CrosshairPainter();
  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .45)
      ..strokeWidth = 1;
    void dashed(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = (b - a) / len;
      for (double d = 0; d < len; d += 7) {
        canvas.drawLine(a + dir * d, a + dir * math.min(d + 3.5, len), paint);
      }
    }

    final c = Offset(s.width / 2, s.height * .5);
    dashed(Offset(s.width / 2, 34), Offset(s.width / 2, s.height - 16));
    dashed(Offset(18, s.height * .62), Offset(s.width - 18, s.height * .62));
    canvas.drawCircle(c, 46, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: .35));
    // Большое светящееся кольцо, как в макете
    canvas.drawCircle(Offset(s.width / 2, s.height * .5), s.width * .52, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Palette.lime.withValues(alpha: .35));
  }

  @override
  bool shouldRepaint(_CrosshairPainter o) => false;
}

const _feetHeroTag = 'live-feet-panel';

/// Во время полёта Hero рисуем только подложку, скругление тает до 0.
Widget _feetShuttle(BuildContext _, Animation<double> a, HeroFlightDirection _, BuildContext _, BuildContext _) {
  final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
  return AnimatedBuilder(
    animation: c,
    builder: (_, _) => FeetPanel(radius: 30 * (1 - c.value), padding: EdgeInsets.zero, child: const SizedBox.expand()),
  );
}

/// Щипок двумя пальцами по блоку открывает карту на весь экран.
class _PinchToOpen extends StatefulWidget {
  const _PinchToOpen({required this.child, required this.onOpen});
  final Widget child;
  final VoidCallback onOpen;
  @override
  State<_PinchToOpen> createState() => _PinchToOpenState();
}

class _PinchToOpenState extends State<_PinchToOpen> {
  final _pts = <int, Offset>{};
  double? _startSpan;
  bool _fired = false;

  double _span() {
    final v = _pts.values.toList();
    return (v[0] - v[1]).distance;
  }

  void _down(PointerDownEvent e) {
    _pts[e.pointer] = e.position;
    if (_pts.length == 2) {
      _startSpan = _span();
      _fired = false;
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pts.containsKey(e.pointer)) return;
    _pts[e.pointer] = e.position;
    if (_pts.length == 2 && _startSpan != null && !_fired && _span() - _startSpan! > 40) {
      _fired = true;
      widget.onOpen();
    }
  }

  void _up(int pointer) {
    _pts.remove(pointer);
    if (_pts.length < 2) _startSpan = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: (e) => _up(e.pointer),
        onPointerCancel: (e) => _up(e.pointer),
        child: widget.child,
      );
}

/// Баланс Л/П и фаза шага под стопами.
class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.eng});
  final LiveEngine eng;

  String _phase(Side side) {
    final h = eng.feet[side]?.heat;
    if (h == null) return '—';
    final heel = h[6] + h[7], fore = h[0] + h[1] + h[2] + h[3];
    if (heel + fore < .15) return 'перенос';
    return heel > fore ? 'пятка' : 'носок';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    const white = Colors.white;
    return ValueListenableBuilder<int>(
      valueListenable: eng.slow,
      builder: (context, _, _) {
        final l = (eng.balanceLeft * 100).round();
        Widget side(String title, int v, CrossAxisAlignment al) => Column(crossAxisAlignment: al, children: [
              Text(title, style: p.t(10.5, c: white.withValues(alpha: .85), w: FontWeight.w800, ls: 1)),
              const SizedBox(height: 4),
              Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('$v', style: p.n(34, c: white)),
                Text('%', style: p.t(12, c: white, w: FontWeight.w700)),
              ]),
            ]);
        return Row(children: [
          side('ЛЕВАЯ · ${_phase(Side.left).toUpperCase()}', l, CrossAxisAlignment.start),
          const Spacer(),
          side('ПРАВАЯ · ${_phase(Side.right).toUpperCase()}', 100 - l, CrossAxisAlignment.end),
        ]);
      },
    );
  }
}

/// Карта стоп на весь экран: щипком приближать, тапом — датчики.
class _FullFeetScreen extends StatefulWidget {
  const _FullFeetScreen({required this.onSensorTap});
  final void Function(Side side, int index) onSensorTap;
  @override
  State<_FullFeetScreen> createState() => _FullFeetScreenState();
}

class _FullFeetScreenState extends State<_FullFeetScreen> {
  final _zoom = TransformationController();

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _resetZoom() => _zoom.value = Matrix4.identity();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final eng = AppScope.of(context).engine;
    final route = ModalRoute.of(context)!;
    // Содержимое появляется, когда блок уже почти развернулся
    final fade = CurvedAnimation(
      parent: route.animation!,
      curve: const Interval(.45, 1, curve: Curves.easeOut),
      reverseCurve: const Interval(.6, 1, curve: Curves.easeIn),
    );
    const white = Colors.white;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(children: [
        const Positioned.fill(
          child: Hero(
            tag: _feetHeroTag,
            flightShuttleBuilder: _feetShuttle,
            child: FeetPanel(radius: 0, padding: EdgeInsets.zero, child: SizedBox.expand()),
          ),
        ),
        Positioned.fill(
          child: FadeTransition(
            opacity: fade,
            child: SafeArea(
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(children: [
                    GlassIconButton(icon: Icons.close_rounded, onTap: () => Navigator.of(context).maybePop()),
                    const Spacer(),
                    Text('КАРТА ДАВЛЕНИЯ', style: p.t(12, c: white.withValues(alpha: .85), w: FontWeight.w800, ls: 1.2)),
                    const Spacer(),
                    GlassIconButton(icon: Icons.center_focus_strong_rounded, onTap: _resetZoom),
                  ]),
                ),
                const SizedBox(height: 6),
                Text('Щипком — приблизить, тап по датчику — подробности',
                    textAlign: TextAlign.center, style: p.t(12, c: white.withValues(alpha: .7), w: FontWeight.w600)),
                Expanded(
                  child: LayoutBuilder(builder: (context, c) {
                    return InteractiveViewer(
                      transformationController: _zoom,
                      minScale: 1,
                      maxScale: 4,
                      boundaryMargin: const EdgeInsets.all(40),
                      child: SizedBox(
                        width: c.maxWidth,
                        height: c.maxHeight,
                        child: Stack(children: [
                          const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _CrosshairPainter()))),
                          Center(
                            child: ListenableBuilder(
                              listenable: eng,
                              builder: (context, _) => FeetView(
                                height: c.maxHeight * .9,
                                alwaysShowSensors: true,
                                heatLeft: eng.feet[Side.left]?.heat,
                                heatRight: eng.feet[Side.right]?.heat,
                                repaint: eng.frame,
                                onSensorTap: widget.onSensorTap,
                              ),
                            ),
                          ),
                        ]),
                      ),
                    );
                  }),
                ),
                Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 16), child: _BalanceRow(eng: eng)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
