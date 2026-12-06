import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/ble_service.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';

/// Поиск и подключение стелек по BLE.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});
  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> with SingleTickerProviderStateMixin {
  final _scanner = InsoleScanner();
  late final AnimationController _radar = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  String? _error;
  String? _connecting;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    _scanner.checkAvailability().then((e) {
      if (mounted) setState(() => _error = e);
      if (e == null && !kIsWeb) _scan();
    });
  }

  Future<void> _scan() async {
    setState(() => _error = null);
    await _scanner.start();
    if (mounted) setState(() => _error = _scanner.error);
    // На web выбор уже сделан в окне Chrome — сразу подключаемся.
    if (kIsWeb && _scanner.results.value.isNotEmpty) _connect(_scanner.results.value.first);
  }

  Future<void> _connect(FoundInsole d) async {
    final s = AppScope.read(context);
    setState(() => _connecting = d.id);
    await _scanner.stop();
    try {
      await s.engine.connectBle(d);
      s.haptic(true);
      if (!mounted) return;
      setState(() => _connecting = null);
      final count = s.engine.links.length;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(count >= 2 ? 'Обе стельки подключены' : 'Стелька подключена. Можно добавить вторую.'),
        behavior: SnackBarBehavior.floating,
      ));
      if (count >= 2) Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) {
        setState(() {
        _connecting = null;
        _error = 'Не удалось подключиться: $e';
      });
      }
    }
  }

  @override
  void dispose() {
    _radar.dispose();
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final eng = AppScope.of(context).engine;
    return ScreenScaffold(
      title: 'Подключение',
      subtitle: 'Стельки «Insole» по Bluetooth LE',
      bottom: PillButton(
        label: kIsWeb ? 'Выбрать стельку в Chrome' : 'Искать снова',
        icon: Icons.bluetooth_searching_rounded,
        expand: true,
        onTap: _connecting == null ? _scan : null,
      ),
      children: [
        SizedBox(
          height: 220,
          child: AnimatedBuilder(
            animation: _radar,
            builder: (_, _) => CustomPaint(painter: _RadarPainter(_radar.value, p), size: Size.infinite),
          ),
        ),
        ListenableBuilder(
          listenable: eng,
          builder: (context, _) => Row(children: [
            for (final side in Side.values) ...[
              Expanded(child: _SideSlot(side: side, connected: eng.links[side])),
              if (side == Side.left) const SizedBox(width: 10),
            ],
          ]),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          Glass(
            tint: Palette.coral.withValues(alpha: .12),
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, color: Palette.coral),
              const SizedBox(width: 10),
              Expanded(child: Text(_error!, style: p.t(13.5, w: FontWeight.w600))),
            ]),
          ),
        ],
        SectionTitle(
          'Найдено',
          trailing: kIsWeb
              ? null
              : GestureDetector(
                  onTap: () => setState(() => _showAll = !_showAll),
                  child: Text(_showAll ? 'Только стельки' : 'Показать все', style: p.t(12.5, c: Palette.violet, w: FontWeight.w700)),
                ),
        ),
        ValueListenableBuilder<List<FoundInsole>>(
          valueListenable: _scanner.results,
          builder: (context, list, _) {
            final shown = _showAll ? list : list.where((e) => e.looksLikeInsole).toList();
            if (shown.isEmpty) {
              return Glass(
                child: Text(
                  kIsWeb
                      ? 'Нажмите кнопку внизу — Chrome покажет список устройств. Web Bluetooth работает в Chrome на компьютере и Android, а на iPhone — в браузере Bluefy (в Safari и Chrome на iPhone его нет).'
                      : 'Включите стельку и поднесите её ближе. Поиск идёт…',
                  style: p.t(13.5, c: p.text2, w: FontWeight.w500, h: 1.35),
                ),
              );
            }
            return Column(children: [
              for (int i = 0; i < shown.length; i++)
                TweenAnimationBuilder<double>(
                  key: ValueKey(shown[i].id),
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 400 + 60 * i),
                  curve: Curves.easeOutBack,
                  builder: (_, v, child) => Opacity(
                    opacity: v.clamp(0, 1),
                    child: Transform.translate(offset: Offset(0, 20 * (1 - v)), child: child),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _DeviceRow(
                      d: shown[i],
                      busy: _connecting == shown[i].id,
                      onTap: _connecting == null ? () => _connect(shown[i]) : null,
                    ),
                  ),
                ),
            ]);
          },
        ),
      ],
    );
  }
}

class _SideSlot extends StatelessWidget {
  const _SideSlot({required this.side, this.connected});
  final Side side;
  final InsoleLink? connected;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final ok = connected != null;
    return Glass(
      radius: 22,
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          width: 34,
          height: 34,
          decoration: BoxDecoration(shape: BoxShape.circle, color: ok ? Palette.lime : p.track),
          child: Center(child: Text(side.short, style: p.t(14, w: FontWeight.w800, c: ok ? const Color(0xFF121214) : p.text2))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(side.title, style: p.t(14, w: FontWeight.w800)),
            Text(ok ? 'Подключена' : 'Ожидание', style: p.t(12, c: ok ? p.accent : p.text3)),
          ]),
        ),
      ]),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.d, required this.busy, this.onTap});
  final FoundInsole d;
  final bool busy;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final bars = ((d.rssi + 100) / 12).clamp(0, 4).round();
    return Pressable(
      onTap: onTap,
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(children: [
          Icon(d.looksLikeInsole ? Icons.do_not_step_rounded : Icons.bluetooth_rounded, color: p.text),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.name, style: p.t(15, w: FontWeight.w800)),
              Text(d.id, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(11.5, c: p.text3, w: FontWeight.w500)),
            ]),
          ),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (int i = 0; i < 4; i++)
              Container(
                margin: const EdgeInsets.only(left: 2),
                width: 4,
                height: 6.0 + i * 4,
                decoration: BoxDecoration(color: i < bars ? p.text : p.track, borderRadius: BorderRadius.circular(2)),
              ),
          ]),
          const SizedBox(width: 12),
          busy
              ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.text))
              : Icon(Icons.add_circle_rounded, color: p.text, size: 26),
        ]),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.t, this.p);
  final double t;
  final Palette p;
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final maxR = math.min(s.width, s.height) / 2;
    for (int i = 0; i < 3; i++) {
      final k = (t + i / 3) % 1.0;
      canvas.drawCircle(
        c,
        maxR * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = (i.isEven ? Palette.violet : p.accent).withValues(alpha: (1 - k) * .8),
      );
    }
    final rect = Rect.fromCircle(center: c, radius: maxR * .9);
    canvas.drawArc(
      rect,
      t * 2 * math.pi,
      .9,
      true,
      Paint()
        ..shader = SweepGradient(
          startAngle: t * 2 * math.pi,
          endAngle: t * 2 * math.pi + .9,
          colors: [Palette.violet.withValues(alpha: 0), Palette.violet.withValues(alpha: .35)],
        ).createShader(rect),
    );
    canvas.drawCircle(c, 34, Paint()..color = p.pillTop);
    final tp = TextPainter(
      text: TextSpan(text: String.fromCharCode(Icons.bluetooth_rounded.codePoint),
          style: TextStyle(fontFamily: Icons.bluetooth_rounded.fontFamily, package: Icons.bluetooth_rounded.fontPackage, fontSize: 30, color: p.pillText)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_RadarPainter o) => true;
}
