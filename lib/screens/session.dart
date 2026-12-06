import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import '../core/app_state.dart';
import '../core/csv_io.dart';
import '../core/models.dart';
import '../ui/charts.dart';
import '../ui/common.dart';
import '../ui/feet.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';
import 'details.dart';

/// Отдельный экран анализа сессии.
class SessionScreen extends StatelessWidget {
  const SessionScreen({super.key, required this.session});
  final SessionData session;
  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      title: session.title,
      subtitle: fmtDate(session.date),
      children: [SessionBody(session: session)],
    );
  }
}

/// Содержимое анализа сессии (используется и в раскрытой карточке истории).
class SessionBody extends StatefulWidget {
  const SessionBody({super.key, required this.session, this.onClose});
  final SessionData session;
  final VoidCallback? onClose;
  @override
  State<SessionBody> createState() => _SessionBodyState();
}

class _SessionBodyState extends State<SessionBody> with SingleTickerProviderStateMixin {
  late final ValueNotifier<double> _cursor = ValueNotifier(_firstStepTime());
  late final Ticker _ticker = createTicker(_onTick);
  Duration _lastTick = Duration.zero;
  bool _playing = false;

  double _firstStepTime() {
    final all = [...widget.session.steps(Side.left), ...widget.session.steps(Side.right)];
    if (all.isEmpty) return widget.session.duration / 2;
    all.sort((a, b) => a.tOn.compareTo(b.tOn));
    return all.first.tOn + all.first.stance / 2;
  }

  void _onTick(Duration d) {
    final dt = (d - _lastTick).inMicroseconds / 1e6;
    _lastTick = d;
    var v = _cursor.value + dt;
    if (v > widget.session.duration) v = 0;
    _cursor.value = v;
  }

  void _togglePlay() {
    setState(() => _playing = !_playing);
    if (_playing) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _cursor.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    final s = widget.session;
    final sb = StringBuffer();
    for (final side in Side.values) {
      final st = s.steps(side);
      if (s.rec(side) == null) continue;
      sb.writeln('# ${side.title} стопа');
      sb.write(stepsToCsv(st));
    }
    final bytes = Uint8List.fromList(utf8.encode(sb.toString()));
    try {
      await FilePicker.saveFile(fileName: '${s.id}_steps.csv', bytes: bytes, mimeType: 'text/csv');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Шаги сохранены в CSV'), behavior: SnackBarBehavior.floating));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не удалось сохранить: $e'), behavior: SnackBarBehavior.floating));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final app = AppScope.of(context);
    final s = widget.session;
    final st = s.stats;
    final dur = math.max(s.duration, .1);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Итог
      Glass(
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Шагов найдено', style: p.t(12.5, c: p.text2)),
              const SizedBox(height: 6),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: st.steps.toDouble()),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, _) => Text('${v.round()}', style: p.n(54)),
                ),
                if (st.labeled != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6, left: 4),
                    child: Text('/ ${st.labeled} по разметке', style: p.t(13, c: p.text2)),
                  ),
              ]),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            _lr(p, 'Л', st.stepsLeft, Palette.violet),
            const SizedBox(height: 6),
            _lr(p, 'П', st.stepsRight, p.accent),
            const SizedBox(height: 6),
            Text(fmtDuration(st.duration), style: p.t(12, c: p.text3)),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      // Стопы в момент курсора
      FeetPanel(
        child: ValueListenableBuilder<double>(
          valueListenable: _cursor,
          builder: (context, t, _) {
            return FeetView(
              height: 230,
              heatLeft: s.left == null ? null : heatAt(s.left!, s.footLeft!, t),
              heatRight: s.right == null ? null : heatAt(s.right!, s.footRight!, t),
              onSensorTap: (side, i) {
                if (s.rec(side) != null) pushScreen(context, SensorScreen(session: s, side: side, channel: i));
              },
            );
          },
        ),
      ),
      const SizedBox(height: 12),
      // Степограмма со скраббером
      Glass(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Степограмма', style: p.t(15, w: FontWeight.w800)),
            const Spacer(),
            ValueListenableBuilder<double>(
              valueListenable: _cursor,
              builder: (_, t, _) => Text('${t.toStringAsFixed(1)} с', style: p.n(16, c: p.text2)),
            ),
            const SizedBox(width: 10),
            GlassIconButton(icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 36, onTap: _togglePlay),
          ]),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (context, c) {
            void seek(double dx) {
              final t = ((dx - 26) / (c.maxWidth - 26)).clamp(0.0, 1.0) * dur;
              _cursor.value = t;
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => seek(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => seek(d.localPosition.dx),
              child: SizedBox(
                height: 96,
                child: ValueListenableBuilder<double>(
                  valueListenable: _cursor,
                  builder: (_, t, _) => CustomPaint(
                    size: Size.infinite,
                    painter: StepogramPainter(
                      left: s.steps(Side.left),
                      right: s.steps(Side.right),
                      labelsLeft: s.labelsLeft,
                      labelsRight: s.labelsRight,
                      t0: 0,
                      t1: dur,
                      p: p,
                      cursor: t,
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 4),
          Text('Перетащите по степограмме — стопы покажут нагрузку в этот момент', style: p.t(11, c: p.text3)),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: StatTile(label: 'Каденс', value: st.cadence > 0 ? st.cadence.round().toString() : '—', unit: 'ш/мин', accent: Palette.limeDeep)),
        const SizedBox(width: 10),
        Expanded(child: StatTile(label: 'Интервал', value: st.strideInterval > 0 ? st.strideInterval.toStringAsFixed(2) : '—', unit: 'с', accent: Palette.violet)),
        const SizedBox(width: 10),
        Expanded(child: StatTile(label: 'Опора', value: st.stance > 0 ? (st.stance * 1000).round().toString() : '—', unit: 'мс', accent: Palette.amber)),
      ]),
      const SizedBox(height: 12),
      Glass(child: BalanceBar(left: st.loadLeft)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: _LinkCard(
            icon: Icons.ssid_chart_rounded,
            title: 'Сигналы',
            subtitle: 'все 8 датчиков',
            onTap: () => pushScreen(context, SensorsScreen(session: s)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _LinkCard(
            icon: Icons.stacked_bar_chart_rounded,
            title: 'Шаги',
            subtitle: 'порог и таблица',
            onTap: () => pushScreen(context, StepsScreen(session: s)),
          ),
        ),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: PillButton(label: 'Экспорт CSV', icon: Icons.ios_share_rounded, light: true, onTap: _export)),
        const SizedBox(width: 10),
        Expanded(
          child: PillButton(
            label: 'Как Live',
            icon: Icons.play_circle_rounded,
            onTap: () {
              app.engine.startReplay(s);
              Navigator.of(context).popUntil((r) => r.isFirst);
              widget.onClose?.call();
              app.onTabRequest?.call(0);
            },
          ),
        ),
      ]),
      if (s.source != SessionSource.team) ...[
        const SizedBox(height: 10),
        Center(
          child: TextButton.icon(
            onPressed: () async {
              await app.deleteSession(s);
              if (context.mounted) {
                widget.onClose?.call();
                if (widget.onClose == null) Navigator.of(context).maybePop();
              }
            },
            icon: const Icon(Icons.delete_outline_rounded, color: Palette.coral, size: 18),
            label: Text('Удалить сессию', style: p.t(13, c: Palette.coral)),
          ),
        ),
      ],
    ]);
  }

  Widget _lr(Palette p, String side, int n, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(side, style: p.t(12, c: p.text2, w: FontWeight.w800)),
        const SizedBox(width: 6),
        Text('$n', style: p.n(20)),
      ]);
}

class _LinkCard extends StatelessWidget {
  const _LinkCard({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Pressable(
      onTap: onTap,
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Icon(icon, color: p.text),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: p.t(14.5, w: FontWeight.w800)),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(11.5, c: p.text2)),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: p.text3),
        ]),
      ),
    );
  }
}
