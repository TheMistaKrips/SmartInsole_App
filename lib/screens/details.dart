import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import '../core/models.dart';
import '../ui/charts.dart';
import '../ui/common.dart';
import '../ui/feet.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';

ChartViewport _viewportFor(SessionData s, {double? span}) {
  final d = math.max(s.duration, 1.0);
  final sp = math.min(span ?? d, d);
  return ChartViewport(minT: 0, maxT: d, t0: 0, t1: sp);
}

Widget _sideChips(SessionData s, Side side, ValueChanged<Side> onChanged) => Row(children: [
      for (final sd in Side.values)
        if (s.rec(sd) != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChipPill(label: sd.title, selected: side == sd, onTap: () => onChanged(sd)),
          ),
    ]);

/// Подсказка по жестам на графиках.
class GestureHints extends StatelessWidget {
  const GestureHints({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget item(IconData i, String t) => Expanded(
          child: Column(children: [
            Icon(i, size: 20, color: p.text2),
            const SizedBox(height: 4),
            Text(t, textAlign: TextAlign.center, style: p.t(11, c: p.text2, w: FontWeight.w600)),
          ]),
        );
    return Glass(
      radius: 20,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      child: Row(children: [
        item(Icons.swipe_rounded, 'Свайп —\nпрокрутка'),
        item(Icons.pinch_rounded, 'Щипок —\nмасштаб'),
        item(Icons.touch_app_rounded, 'Двойной тап —\nвся запись'),
      ]),
    );
  }
}

// ---------------------------------------------------------------- Все датчики
class SensorsScreen extends StatefulWidget {
  const SensorsScreen({super.key, required this.session, this.side = Side.right});
  final SessionData session;
  final Side side;
  @override
  State<SensorsScreen> createState() => _SensorsScreenState();
}

class _SensorsScreenState extends State<SensorsScreen> {
  late Side _side = widget.session.rec(widget.side) != null ? widget.side : (widget.session.left != null ? Side.left : Side.right);
  late final ChartViewport _vp = _viewportFor(widget.session, span: 6)..set(math.max(0, widget.session.duration - 6), widget.session.duration);
  int _win = 1;
  late final _env = <Side, List<double>>{};

  static const _wins = [2.0, 6.0, 30.0, 1e9];

  void _setWin(int i) {
    setState(() => _win = i);
    final span = math.min(_wins[i], _vp.fullSpan);
    final c = (_vp.t0 + _vp.t1) / 2;
    _vp.set(c - span / 2, c + span / 2);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = widget.session;
    final r = s.rec(_side)!;
    final f = s.foot(_side)!;
    final env = _env.putIfAbsent(_side, () => overviewEnvelope(r, 160));
    return ScreenScaffold(
      title: 'Все датчики',
      subtitle: '${s.title} · ${_side.title.toLowerCase()} стопа',
      children: [
        _sideChips(s, _side, (v) => setState(() => _side = v)),
        const SizedBox(height: 12),
        Segmented(items: const ['2 с', '6 с', '30 с', 'Всё'], index: _win, onChanged: _setWin, height: 34),
        const SizedBox(height: 12),
        Minimap(envelope: env, viewport: _vp, steps: s.steps(_side)),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth > 460 ? 2 : 2;
          final w = (c.maxWidth - 10 * (cols - 1)) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (int ch = 0; ch < math.min(8, r.channels); ch++)
              SizedBox(
                width: w,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 380 + ch * 70),
                  curve: Curves.easeOutBack,
                  builder: (_, v, child) => Opacity(
                    opacity: v.clamp(0, 1),
                    child: Transform.scale(scale: .9 + .1 * v, child: child),
                  ),
                  child: Pressable(
                    onTap: () => pushScreen(context, SensorScreen(session: s, side: _side, channel: ch)),
                    child: Glass(
                      radius: 22,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(color: Palette.ch(ch), shape: BoxShape.circle),
                            child: Center(child: Text('${ch + 1}', style: p.t(11, c: Colors.white, w: FontWeight.w800))),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(sensorNames[ch], maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(12.5, w: FontWeight.w700))),
                        ]),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 70,
                          child: AnimatedBuilder(
                            animation: _vp,
                            builder: (_, _) => CustomPaint(
                              size: Size.infinite,
                              painter: SparkPainter(r, ch, Palette.ch(ch), _vp.t0, _vp.t1, p),
                            ),
                          ),
                        ),
                        Row(children: [
                          Text('${(f.sensorShare[ch] * 100).round()}%', style: p.n(18)),
                          const SizedBox(width: 4),
                          Text('нагрузки', style: p.t(11, c: p.text3)),
                          const Spacer(),
                          Text('${f.sensorPeak[ch].round()} мВ', style: p.t(11, c: p.text2)),
                        ]),
                      ]),
                    ),
                  ),
                ),
              ),
          ]);
        }),
        const SizedBox(height: 14),
        const GestureHints(),
      ],
    );
  }
}

// ---------------------------------------------------------------- Один датчик
class SensorScreen extends StatefulWidget {
  const SensorScreen({super.key, required this.session, required this.side, required this.channel});
  final SessionData session;
  final Side side;
  final int channel;
  @override
  State<SensorScreen> createState() => _SensorScreenState();
}

class _SensorScreenState extends State<SensorScreen> {
  late int _ch = widget.channel;
  late final ChartViewport _vp = _viewportFor(widget.session, span: 8);
  late final List<double> _env = overviewEnvelope(widget.session.rec(widget.side)!, 160);

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final r = s.rec(widget.side)!;
    final f = s.foot(widget.side)!;
    final heat = List<double>.generate(8, (i) => i == _ch ? 1.0 : f.sensorShare[i] * 1.6);
    return ScreenScaffold(
      title: 'Д${_ch + 1} · ${sensorNames[_ch]}',
      subtitle: '${widget.side.title} стопа · ${s.title}',
      children: [
        FeetPanel(
          padding: const EdgeInsets.all(10),
          child: FeetView(
            key: ValueKey(_ch),
            height: 250,
            alwaysShowSensors: true,
            showCop: false,
            highlight: (widget.side, _ch),
            heatLeft: widget.side == Side.left ? heat : null,
            heatRight: widget.side == Side.right ? heat : null,
            onSensorTap: (side, i) {
              if (side == widget.side) setState(() => _ch = i);
            },
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: StatTile(label: 'Доля нагрузки', value: '${(f.sensorShare[_ch] * 100).round()}', unit: '%', accent: Palette.ch(_ch))),
          const SizedBox(width: 10),
          Expanded(child: StatTile(label: 'Пик', value: '${f.sensorPeak[_ch].round()}', unit: 'мВ')),
          const SizedBox(width: 10),
          Expanded(child: StatTile(label: 'Размах', value: '${f.sensorP2p[_ch].round()}', unit: 'мВ')),
        ]),
        const SizedBox(height: 12),
        Glass(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(children: [
            InteractiveChart(
              lines: [ChartLine(r, _ch, Palette.ch(_ch), width: 1.8, fill: true)],
              viewport: _vp,
              steps: s.steps(widget.side),
              height: 230,
            ),
            const SizedBox(height: 10),
            Minimap(envelope: _env, viewport: _vp, steps: s.steps(widget.side)),
          ]),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 36,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (int c = 0; c < math.min(8, r.channels); c++)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChipPill(label: 'Д${c + 1}', color: Palette.ch(c), selected: c == _ch, onTap: () => setState(() => _ch = c)),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        const GestureHints(),
      ],
    );
  }
}

// ---------------------------------------------------------------- Шаги
class StepsScreen extends StatefulWidget {
  const StepsScreen({super.key, required this.session, this.side});
  final SessionData session;
  final Side? side;
  @override
  State<StepsScreen> createState() => _StepsScreenState();
}

class _StepsScreenState extends State<StepsScreen> {
  late Side _side = widget.side != null && widget.session.rec(widget.side!) != null
      ? widget.side!
      : (widget.session.right != null ? Side.right : Side.left);
  late final ChartViewport _vp = _viewportFor(widget.session, span: 10);
  final _env = <Side, List<double>>{};

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = widget.session;
    final r = s.rec(_side)!;
    final det = s.det(_side)!;
    final steps = det.steps;
    final series = ListSeries(r.time, [det.env, det.thr]);
    final env = _env.putIfAbsent(_side, () => overviewEnvelope(r, 160));
    final stride = <double>[];
    for (int i = 1; i < steps.length; i++) {
      final g = steps[i].tOn - steps[i - 1].tOn;
      if (g > .3 && g < 3) stride.add(g);
    }
    final ms = median(stride);
    final varPct = ms > 0 ? stdev(stride) / ms * 100 : 0;
    return ScreenScaffold(
      title: 'Шаги',
      subtitle: '${s.title} · найдено ${steps.length}',
      children: [
        _sideChips(s, _side, (v) => setState(() => _side = v)),
        const SizedBox(height: 12),
        Glass(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('Огибающая и порог', style: p.t(15, w: FontWeight.w800)),
              const Spacer(),
              Container(width: 14, height: 3, color: Palette.violet),
              const SizedBox(width: 4),
              Text('сигнал', style: p.t(11, c: p.text2)),
              const SizedBox(width: 10),
              Container(width: 14, height: 2, color: p.text),
              const SizedBox(width: 4),
              Text('порог', style: p.t(11, c: p.text2)),
            ]),
            const SizedBox(height: 10),
            InteractiveChart(
              lines: [
                ChartLine(series, 0, Palette.violet, width: 2, fill: true),
                ChartLine(series, 1, p.text, width: 1.3, dashed: true),
              ],
              viewport: _vp,
              steps: steps,
              symmetric: false,
              height: 210,
            ),
            const SizedBox(height: 10),
            Minimap(envelope: env, viewport: _vp, steps: steps),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: StatTile(label: 'Опора', value: '${(median(steps.map((e) => e.stance).toList()) * 1000).round()}', unit: 'мс', accent: Palette.amber)),
          const SizedBox(width: 10),
          Expanded(child: StatTile(label: 'Интервал', value: ms.toStringAsFixed(2), unit: 'с', accent: Palette.violet)),
          const SizedBox(width: 10),
          Expanded(child: StatTile(label: 'Ритм', value: '±${varPct.round()}', unit: '%', accent: Palette.limeDeep)),
        ]),
        const SizedBox(height: 12),
        Glass(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Степограмма', style: p.t(15, w: FontWeight.w800)),
            const SizedBox(height: 8),
            SizedBox(
              height: 92,
              child: AnimatedBuilder(
                animation: _vp,
                builder: (_, _) => CustomPaint(
                  size: Size.infinite,
                  painter: StepogramPainter(
                    left: s.steps(Side.left),
                    right: s.steps(Side.right),
                    labelsLeft: s.labelsLeft,
                    labelsRight: s.labelsRight,
                    t0: _vp.t0,
                    t1: _vp.t1,
                    p: p,
                  ),
                ),
              ),
            ),
            if (s.labelsLeft != null || s.labelsRight != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Серые риски снизу — ручная разметка команды', style: p.t(11, c: p.text3)),
              ),
          ]),
        ),
        const SectionTitle('Таблица шагов'),
        Glass(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Column(children: [
            _row(p, ['№', 'Начало', 'Опора', 'Пик'], header: true),
            for (final st in steps)
              Pressable(
                scale: .98,
                onTap: () {
                  final span = math.min(_vp.span, 4.0);
                  _vp.set(st.tOn - span / 3, st.tOn - span / 3 + span);
                },
                child: _row(p, [
                  '${st.id}',
                  '${st.tOn.toStringAsFixed(2)} с',
                  '${(st.stance * 1000).round()} мс',
                  st.peak.toStringAsFixed(0),
                ]),
              ),
            if (steps.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('Шаги не найдены. Попробуйте снизить чувствительность в настройках.', style: p.t(13, c: p.text2)),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        const GestureHints(),
      ],
    );
  }

  Widget _row(Palette p, List<String> cells, {bool header = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          for (int i = 0; i < cells.length; i++)
            Expanded(
              flex: i == 0 ? 1 : 2,
              child: Text(cells[i],
                  style: header ? p.t(11, c: p.text3, w: FontWeight.w800, ls: .6) : p.t(13.5, w: i == 0 ? FontWeight.w800 : FontWeight.w600)),
            ),
        ]),
      );
}
