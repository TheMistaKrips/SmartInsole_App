import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/analysis.dart';
import '../core/app_state.dart';
import '../ui/common.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';
import 'session.dart';

/// Импорт CSV: записи стелек (`t_us;c1..c8;`) и разметка шагов (`*_steps.csv`).
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key, this.onImported, this.pushed = false});
  final VoidCallback? onImported;

  /// Открыт отдельным экраном (из настроек): есть кнопка «назад» и свой Scaffold.
  final bool pushed;
  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _dash = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  bool _busy = false;
  List<SessionData> _last = const [];

  @override
  void dispose() {
    _dash.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final app = AppScope.read(context);
    try {
      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['csv', 'txt']);
      if (files.isEmpty) return;
      setState(() => _busy = true);
      final map = <String, String>{};
      for (final f in files) {
        final bytes = await f.readAsBytes();
        map[f.name] = utf8.decode(bytes, allowMalformed: true);
      }
      final added = await app.importFiles(map);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _last = added;
      });
      app.haptic(true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(added.isEmpty ? 'В файлах не нашлось данных стелек' : 'Добавлено сессий: ${added.length}'),
        behavior: SnackBarBehavior.floating,
      ));
      if (added.length == 1) pushScreen(context, SessionScreen(session: added.first));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка импорта: $e'), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final app = AppScope.of(context);
    final team = app.sessions.where((s) => s.source == SessionSource.team).toList();
    final imported = app.sortedSessions.where((s) => s.source == SessionSource.imported).toList();
    final body = SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 8, 20, widget.pushed ? 40 : 120),
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            children: [
              if (widget.pushed) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: GlassIconButton(icon: Icons.arrow_back_ios_new_rounded, onTap: () => Navigator.of(context).maybePop()),
                ),
                const SizedBox(height: 12),
              ],
              Text('Импорт', style: p.t(34, w: FontWeight.w800, ls: -1.2)),
              Text('Графики и шаги из CSV-записей', style: p.t(13, c: p.text2, w: FontWeight.w500)),
              const SizedBox(height: 16),
              Pressable(
                onTap: _busy ? null : _pick,
                scale: .98,
                child: AnimatedBuilder(
                  animation: _dash,
                  builder: (_, child) => CustomPaint(foregroundPainter: _DashedBorder(_dash.value, p), child: child),
                  child: Glass(
                    radius: 28,
                    padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
                    child: Column(children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [p.pillTop, p.pillBottom]),
                        ),
                        child: _busy
                            ? Padding(padding: const EdgeInsets.all(18), child: CircularProgressIndicator(strokeWidth: 2.5, color: p.pillText))
                            : Icon(Icons.upload_file_rounded, color: p.pillText, size: 28),
                      ),
                      const SizedBox(height: 14),
                      Text('Выберите CSV-файлы', style: p.t(18, w: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(
                        'Можно сразу несколько: *_left.csv и *_right.csv объединятся в одну сессию, '
                        '*_steps.csv подтянется как разметка.',
                        textAlign: TextAlign.center,
                        style: p.t(13, c: p.text2, w: FontWeight.w500, h: 1.35),
                      ),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Glass(
                radius: 20,
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Icon(Icons.description_outlined, color: p.text2, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Формат: t_us;c1;…;c8; — время в мкс и 8 каналов в мВ, разделитель «;».',
                        style: p.t(12.5, c: p.text2, w: FontWeight.w500)),
                  ),
                ]),
              ),
              if (_last.isNotEmpty) ...[
                const SectionTitle('Только что добавлено'),
                for (final s in _last) _RecRow(session: s),
              ],
              const SectionTitle('Записи команды'),
              for (int i = 0; i < team.length; i++)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 420 + i * 90),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(30 * (1 - v), 0), child: child)),
                  child: _RecRow(session: team[i]),
                ),
              if (imported.isNotEmpty) ...[
                const SectionTitle('Импортированные'),
                for (final s in imported) _RecRow(session: s),
              ],
            ],
          ),
        ),
      ),
    );
    return widget.pushed ? Scaffold(backgroundColor: Colors.transparent, body: body) : body;
  }
}

class _RecRow extends StatelessWidget {
  const _RecRow({required this.session});
  final SessionData session;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final st = session.stats;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => pushScreen(context, SessionScreen(session: session)),
        child: Glass(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: p.track, borderRadius: BorderRadius.circular(14)),
              child: Center(child: Text('${st.steps}', style: p.n(18))),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(session.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(15, w: FontWeight.w800)),
                Text(
                  '${fmtDuration(st.duration)} · Л ${st.stepsLeft} / П ${st.stepsRight}'
                  '${st.labeled != null ? ' · разметка ${st.labeled}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: p.t(12, c: p.text2, w: FontWeight.w500),
                ),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: p.text3),
          ]),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder(this.t, this.p);
  final double t;
  final Palette p;
  @override
  void paint(Canvas canvas, Size s) {
    final r = RRect.fromRectAndRadius((Offset.zero & s).deflate(5), const Radius.circular(24));
    final path = Path()..addRRect(r);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = p.text.withValues(alpha: .35);
    for (final m in path.computeMetrics()) {
      final off = t * 24;
      for (double d = off; d < m.length; d += 12) {
        canvas.drawPath(m.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder o) => o.t != t;
}
