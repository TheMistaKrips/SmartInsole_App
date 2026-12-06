import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/protocol.dart';
import '../ui/common.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';

/// Подробности о подключённой стельке.
class DeviceScreen extends StatelessWidget {
  const DeviceScreen({super.key, required this.side});
  final Side side;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final app = AppScope.of(context);
    final eng = app.engine;
    return ListenableBuilder(
      listenable: eng,
      builder: (context, _) {
        final link = eng.links[side];
        final foot = eng.feet[side];
        if (link == null) {
          return ScreenScaffold(title: '${side.title} стелька', children: [
            Glass(child: Text('Стелька отключена', style: p.t(15, c: p.text2))),
          ]);
        }
        final bat = link.battery;
        final mode = link.mode;
        return ScreenScaffold(
          title: link.name,
          subtitle: '${side.title} стелька · ${link.connected ? 'на связи' : 'нет связи'}',
          children: [
            Row(children: [
              Expanded(
                child: Glass(
                  child: Column(children: [
                    SizedBox(
                      width: 110,
                      height: 110,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: (bat?.percent ?? 0) / 100),
                        duration: const Duration(milliseconds: 1100),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => CustomPaint(
                          painter: _BatteryRing(v, p),
                          child: Center(
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(bat == null ? '—' : '${(v * 100).round()}', style: p.n(34)),
                              Text('%', style: p.t(12, c: p.text2)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(bat == null ? 'Батарея неизвестна' : '${(bat.mv / 1000).toStringAsFixed(2)} В',
                        style: p.t(12.5, c: p.text2)),
                  ]),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Glass(
                  child: ValueListenableBuilder<int>(
                    valueListenable: eng.frame,
                    builder: (context, tick, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Поток', style: p.t(13, c: p.text2)),
                      const SizedBox(height: 6),
                      Text((foot?.rate ?? 0).toStringAsFixed(0), style: p.n(34)),
                      Text('кадров/с', style: p.t(12, c: p.text2)),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 34,
                        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          for (int i = 0; i < 14; i++)
                            Expanded(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                height: 8 + 24 * (.5 + .5 * math.sin(tick * .35 + i * .8)).abs() * ((foot?.rate ?? 0) > 0 ? 1 : .1),
                                decoration: BoxDecoration(
                                  color: i.isEven ? Palette.violet : p.accent,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ]),
            const SectionTitle('Устройство'),
            Glass(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(children: [
                _kv(p, 'Модель', link.info ?? 'Insole'),
                _kv(p, 'Сторона', side.title),
                _kv(p, 'Датчиков', '${link.channels}'),
                _kv(p, 'Частота', '${link.sampleRate.round()} Гц'),
                _kv(p, 'Диапазон', mode == null ? '±2048 мВ' : '${mode.minMv}…${mode.maxMv} мВ'),
                _kv(p, 'Кадр', '${PacketParser.frameSize(link.channels)} байт'),
                _kv(p, 'API', link.apiVersion == null ? '—' : 'v${link.apiVersion}'),
                _kv(p, 'MTU', '${link.mtu}'),
                _kv(p, 'Принято', '${link.packets} кадров · ${(link.bytes / 1024).toStringAsFixed(1)} КБ'),
              ]),
            ),
            const SizedBox(height: 16),
            PillButton(
              label: 'Обнулить датчики',
              icon: Icons.exposure_zero_rounded,
              light: true,
              expand: true,
              onTap: () {
                eng.resetBaseline();
                app.haptic(true);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Базовая линия сброшена — постойте спокойно пару секунд'),
                  behavior: SnackBarBehavior.floating,
                ));
              },
            ),
            const SizedBox(height: 10),
            PillButton(
              label: 'Отключить',
              icon: Icons.link_off_rounded,
              expand: true,
              accent: Palette.coral,
              onTap: () async {
                await eng.disconnect(side);
                if (context.mounted) Navigator.of(context).maybePop();
              },
            ),
          ],
        );
      },
    );
  }

  Widget _kv(Palette p, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Text(k, style: p.t(14, c: p.text2, w: FontWeight.w600)),
          const SizedBox(width: 12),
          Expanded(child: Text(v, textAlign: TextAlign.right, style: p.t(14, w: FontWeight.w700))),
        ]),
      );
}

class _BatteryRing extends CustomPainter {
  _BatteryRing(this.v, this.p);
  final double v;
  final Palette p;
  @override
  void paint(Canvas canvas, Size s) {
    final rect = (Offset.zero & s).deflate(6);
    canvas.drawArc(rect, 0, 2 * math.pi, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..color = p.track);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * v,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = v < .2 ? Palette.coral : Palette.limeDeep,
    );
  }

  @override
  bool shouldRepaint(_BatteryRing o) => o.v != v;
}
