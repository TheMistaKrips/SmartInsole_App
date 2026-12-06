import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../ui/common.dart';
import '../ui/feet.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';
import 'connect.dart';

/// Первый запуск: живые точки-стопы, кнопки «Подключить» и «Демо».
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();
  final _hl = List<double>.filled(8, 0), _hr = List<double>.filled(8, 0);

  @override
  void initState() {
    super.initState();
    _c.addListener(_walk);
  }

  // Имитация переката стопы: пятка → свод → плюсна → палец, ноги в противофазе.
  void _walk() {
    double bump(double x, double c, double w) => math.exp(-math.pow((x - c) / w, 2).toDouble());
    void fill(List<double> h, double ph) {
      final x = ph % 1.0;
      h[6] = bump(x, .12, .09);
      h[7] = bump(x, .14, .09) * .9;
      h[5] = bump(x, .25, .08) * .5;
      h[4] = bump(x, .3, .08) * .6;
      h[1] = bump(x, .38, .07);
      h[2] = bump(x, .4, .07) * .9;
      h[3] = bump(x, .38, .07) * .7;
      h[0] = bump(x, .48, .06);
    }

    fill(_hl, _c.value);
    fill(_hr, _c.value + .5);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = AppScope.of(context);
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Text('SMART INSOLE', style: p.t(12, w: FontWeight.w800, ls: 2, c: p.text2)),
              ]),
              const SizedBox(height: 14),
              Text('Каждый шаг —\nв точках.', style: p.t(38, w: FontWeight.w800, ls: -1.4, h: 1.05)),
              const SizedBox(height: 10),
              Text('Живые графики со стелек по Bluetooth, адаптивный детектор шага и разбор записей из CSV.',
                  style: p.t(15, c: p.text2, w: FontWeight.w500, h: 1.35)),
              const SizedBox(height: 16),
              Expanded(
                child: FeetPanel(
                  child: LayoutBuilder(
                    builder: (context, c) => FeetView(
                      heatLeft: _hl,
                      heatRight: _hr,
                      height: c.maxHeight,
                      repaint: _c,
                      onSensorTap: (_, _) {},
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              PillButton(
                label: 'Подключить стельки',
                icon: Icons.bluetooth_rounded,
                expand: true,
                onTap: () async {
                  s.finishOnboarding(withDemo: false);
                  await Future<void>.delayed(const Duration(milliseconds: 50));
                  if (context.mounted) pushScreen(context, const ConnectScreen());
                },
              ),
              const SizedBox(height: 10),
              PillButton(
                label: 'Смотреть демо',
                icon: Icons.play_arrow_rounded,
                light: true,
                expand: true,
                onTap: () => s.finishOnboarding(withDemo: true),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
