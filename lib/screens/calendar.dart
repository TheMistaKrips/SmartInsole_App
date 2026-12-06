import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import '../core/app_state.dart';
import '../ui/common.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';
import 'session.dart';

/// Цели для колец дня.
const _goalSteps = 100, _goalSeconds = 120.0, _goalSessions = 3;

class _DayStats {
  int steps = 0;
  double seconds = 0;
  final List<SessionData> sessions = [];
  List<double> get rings => [
        (steps / _goalSteps).clamp(0.0, 1.0),
        (seconds / _goalSeconds).clamp(0.0, 1.0),
        (sessions.length / _goalSessions).clamp(0.0, 1.0),
      ];
}

const ringColors = [Palette.violet, Palette.limeDeep, Palette.amber];

/// Календарь активности в духе Apple Fitness: кольца по дням, месяцы листаются свайпом.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late final DateTime _base;
  late final PageController _pc;
  late DateTime _month;
  DateTime? _selected;
  final Map<DateTime, _DayStats> _days = {};

  static DateTime _d(DateTime x) => DateTime(x.year, x.month, x.day);

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    for (final s in app.sessions) {
      final st = _days.putIfAbsent(_d(s.date), _DayStats.new);
      st.steps += s.stats.steps;
      st.seconds += s.stats.duration;
      st.sessions.add(s);
    }
    final latest = app.sortedSessions.isEmpty ? DateTime.now() : app.sortedSessions.first.date;
    _base = DateTime(DateTime.now().year, DateTime.now().month);
    _month = DateTime(latest.year, latest.month);
    _selected = _d(latest);
    _pc = PageController(initialPage: 1200 + _monthsBetween(_base, _month));
  }

  int _monthsBetween(DateTime a, DateTime b) => (b.year - a.year) * 12 + b.month - a.month;
  DateTime _monthOf(int page) => DateTime(_base.year, _base.month + page - 1200);

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final sel = _selected == null ? null : _days[_selected!];
    return ScreenScaffold(
      title: 'Календарь',
      subtitle: 'Кольца: шаги · время · сессии',
      children: [
        Glass(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(children: [
            Row(children: [
              GlassIconButton(
                icon: Icons.chevron_left_rounded,
                size: 36,
                onTap: () => _pc.previousPage(duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text('${monthsNom[_month.month - 1]} ${_month.year}',
                      key: ValueKey(_month), textAlign: TextAlign.center, style: p.t(18, w: FontWeight.w800)),
                ),
              ),
              GlassIconButton(
                icon: Icons.chevron_right_rounded,
                size: 36,
                onTap: () => _pc.nextPage(duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              for (final w in const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'])
                Expanded(child: Center(child: Text(w, style: p.t(11, c: p.text3, w: FontWeight.w800)))),
            ]),
            const SizedBox(height: 6),
            LayoutBuilder(builder: (context, c) {
              final cell = c.maxWidth / 7;
              return SizedBox(
                height: cell * 6 + 6 * 4,
                child: PageView.builder(
                  controller: _pc,
                  onPageChanged: (i) {
                    AppScope.read(context).haptic();
                    setState(() => _month = _monthOf(i));
                  },
                  itemBuilder: (context, page) => _MonthGrid(
                    month: _monthOf(page),
                    cell: cell,
                    days: _days,
                    selected: _selected,
                    onSelect: (d) {
                      AppScope.read(context).haptic();
                      setState(() => _selected = d);
                    },
                  ),
                ),
              );
            }),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          for (int i = 0; i < 3; i++) ...[
            Container(width: 10, height: 10, decoration: BoxDecoration(color: ringColors[i], shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Expanded(
              child: Text(['Шаги · $_goalSteps', 'Время · 2 мин', 'Сессии · $_goalSessions'][i],
                  style: p.t(11.5, c: p.text2), overflow: TextOverflow.ellipsis),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 450),
          switchInCurve: Curves.easeOutBack,
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(a), child: c),
          ),
          child: _selected == null
              ? const SizedBox()
              : _DayCard(key: ValueKey(_selected), day: _selected!, stats: sel),
        ),
      ],
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.cell, required this.days, required this.selected, required this.onSelect});
  final DateTime month;
  final double cell;
  final Map<DateTime, _DayStats> days;
  final DateTime? selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final first = DateTime(month.year, month.month, 1);
    final offset = first.weekday - 1;
    final count = DateTime(month.year, month.month + 1, 0).day;
    final today = DateTime.now();
    return Wrap(runSpacing: 4, children: [
      for (int i = 0; i < offset; i++) SizedBox(width: cell, height: cell),
      for (int d = 1; d <= count; d++)
        Builder(builder: (context) {
          final date = DateTime(month.year, month.month, d);
          final st = days[date];
          final isSel = selected == date;
          final isToday = today.year == date.year && today.month == date.month && today.day == d;
          return GestureDetector(
            onTap: () => onSelect(date),
            child: SizedBox(
              width: cell,
              height: cell,
              child: Stack(alignment: Alignment.center, children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: cell - 4,
                  height: cell - 4,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSel ? p.text.withValues(alpha: .08) : Colors.transparent,
                    border: Border.all(color: isSel ? p.text.withValues(alpha: .4) : Colors.transparent, width: 1.2),
                  ),
                ),
                TweenAnimationBuilder<double>(
                  key: ValueKey('${month.month}-$d'),
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 700 + (offset + d) * 18),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, _) => CustomPaint(
                    size: Size.square(cell - 8),
                    painter: RingsPainter(st?.rings ?? const [0, 0, 0], v, p, thin: true),
                  ),
                ),
                Text('$d',
                    style: p.t(cell > 44 ? 12 : 10.5,
                        w: FontWeight.w800, c: isToday ? Palette.coral : (st != null ? p.text : p.text3))),
              ]),
            ),
          );
        }),
    ]);
  }
}

/// Три концентрических кольца активности.
class RingsPainter extends CustomPainter {
  RingsPainter(this.values, this.progress, this.p, {this.thin = false});
  final List<double> values;
  final double progress;
  final Palette p;
  final bool thin;
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final sw = thin ? math.max(2.2, s.width * .075) : s.width * .085;
    for (int i = 0; i < 3; i++) {
      final r = s.width / 2 - sw / 2 - i * (sw + (thin ? 1.2 : 3));
      if (r <= 2) continue;
      final rect = Rect.fromCircle(center: c, radius: r);
      canvas.drawArc(rect, 0, 2 * math.pi, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..color = ringColors[i].withValues(alpha: .16));
      final v = values[i] * progress;
      if (v <= 0) continue;
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * v,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = sw
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            startAngle: -math.pi / 2,
            endAngle: 3 * math.pi / 2,
            colors: [ringColors[i], Color.lerp(ringColors[i], Colors.white, .35)!],
            transform: const GradientRotation(-math.pi / 2),
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(RingsPainter o) => o.progress != progress || o.values != values || o.p != p;
}

class _DayCard extends StatelessWidget {
  const _DayCard({super.key, required this.day, required this.stats});
  final DateTime day;
  final _DayStats? stats;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final st = stats;
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1200),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => CustomPaint(size: const Size.square(96), painter: RingsPainter(st?.rings ?? const [0, 0, 0], v, p)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${day.day} ${monthsGen[day.month - 1]}', style: p.t(20, w: FontWeight.w800)),
              const SizedBox(height: 8),
              _kv(p, 'Шаги', '${st?.steps ?? 0}', ringColors[0]),
              _kv(p, 'Время', fmtDuration(st?.seconds ?? 0), ringColors[1]),
              _kv(p, 'Сессии', '${st?.sessions.length ?? 0}', ringColors[2]),
            ]),
          ),
        ]),
        if (st != null) ...[
          const SizedBox(height: 10),
          for (final s in st.sessions)
            Pressable(
              scale: .98,
              onTap: () => pushScreen(context, SessionScreen(session: s)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Icon(Icons.directions_walk_rounded, color: p.text2, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s.title, style: p.t(14, w: FontWeight.w700))),
                  Text('${s.stats.steps} ш.', style: p.t(13, c: p.text2)),
                  Icon(Icons.chevron_right_rounded, color: p.text3),
                ]),
              ),
            ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('В этот день записей нет', style: p.t(13, c: p.text3)),
          ),
      ]),
    );
  }

  Widget _kv(Palette p, String k, String v, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(k, style: p.t(12.5, c: p.text2)),
          const Spacer(),
          Text(v, style: p.n(17)),
        ]),
      );
}
