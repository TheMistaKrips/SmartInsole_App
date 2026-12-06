import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../ui/common.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';
import 'connect.dart';
import 'device.dart';
import 'import.dart';

/// Версия приложения — держите в согласии с `version:` в pubspec.yaml.
const appVersion = '0.1.0';
const appBuild = '1';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _reanalyzing = false;
  double? _k, _thr, _run;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = AppScope.of(context);
    final eng = s.engine;
    final k = _k ?? s.k, thr = _thr ?? s.constThreshold, run = _run ?? s.minRun.toDouble();
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            children: [
              Text('Настройки', style: p.t(34, w: FontWeight.w800, ls: -1.2)),
              const SectionTitle('Стельки'),
              ListenableBuilder(
                listenable: eng,
                builder: (context, _) => Glass(
                  padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                  child: Column(children: [
                    for (final side in Side.values)
                      SettingRow(
                        icon: Icons.do_not_step_rounded,
                        title: '${side.title} стелька',
                        subtitle: eng.links[side] == null
                            ? 'Не подключена'
                            : '${eng.links[side]!.name} · ${eng.links[side]!.battery?.percent ?? '—'}%',
                        trailing: Icon(Icons.chevron_right_rounded, color: p.text3),
                        onTap: () => pushScreen(context, eng.links[side] != null ? DeviceScreen(side: side) : const ConnectScreen()),
                      ),
                  ]),
                ),
              ),
              const SectionTitle('Детектор шага'),
              Glass(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Порог', style: p.t(15, w: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Segmented(
                    items: const ['Адаптивный', 'Константа'],
                    index: s.adaptive ? 0 : 1,
                    height: 34,
                    onChanged: (i) => s.setDetector(adaptive: i == 0),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.adaptive
                        ? 'Порог = среднее + k·СКО огибающей за 3 с, не ниже шумового пола. Подстраивается под человека и обувь.'
                        : 'Постоянный порог огибающей, как в исходной версии. Нужно подбирать вручную.',
                    style: p.t(12.5, c: p.text2, w: FontWeight.w500, h: 1.35),
                  ),
                  const SizedBox(height: 14),
                  AnimatedCrossFade(
                    duration: const Duration(milliseconds: 300),
                    crossFadeState: s.adaptive ? CrossFadeState.showFirst : CrossFadeState.showSecond,
                    firstChild: _sliderBlock(p, 'Чувствительность k', k.toStringAsFixed(2),
                        GlassSlider(
                          value: k,
                          min: .3,
                          max: 2.0,
                          divisions: 34,
                          onChanged: (v) => setState(() => _k = v),
                          onChangeEnd: (v) {
                            s.setDetector(k: v);
                            setState(() => _k = null);
                          },
                        ),
                        'меньше — чувствительнее'),
                    secondChild: _sliderBlock(p, 'Порог огибающей', '${thr.round()} мВ',
                        GlassSlider(
                          value: thr,
                          min: 10,
                          max: 300,
                          divisions: 58,
                          onChanged: (v) => setState(() => _thr = v),
                          onChangeEnd: (v) {
                            s.setDetector(constThreshold: v);
                            setState(() => _thr = null);
                          },
                        ),
                        'сумма |сигнал − база| по каналам'),
                  ),
                  const SizedBox(height: 10),
                  _sliderBlock(p, 'Подтверждение серией', _stepsWord(run.round()),
                      GlassSlider(
                        value: run,
                        min: 1,
                        max: 8,
                        divisions: 7,
                        onChanged: (v) => setState(() => _run = v),
                        onChangeEnd: (v) {
                          s.setDetector(minRun: v.round());
                          setState(() => _run = null);
                        },
                      ),
                      'шаги засчитываются после ритмичной серии'),
                  const SizedBox(height: 12),
                  PillButton(
                    label: _reanalyzing ? 'Пересчитываю…' : 'Пересчитать все сессии',
                    icon: Icons.refresh_rounded,
                    light: true,
                    expand: true,
                    height: 46,
                    onTap: _reanalyzing
                        ? null
                        : () async {
                            setState(() => _reanalyzing = true);
                            await s.reanalyze();
                            if (mounted) setState(() => _reanalyzing = false);
                          },
                  ),
                ]),
              ),
              const SectionTitle('Режимы'),
              Glass(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Column(children: [
                  SettingRow(
                    icon: Icons.play_circle_outline_rounded,
                    title: 'Демо-режим',
                    subtitle: 'Запись команды как живой поток',
                    trailing: GlassToggle(value: s.demo, onChanged: s.setDemo),
                  ),
                  SettingRow(
                    icon: Icons.auto_awesome_rounded,
                    title: 'Анимации',
                    subtitle: 'Фон, пружины, волна датчиков',
                    trailing: GlassToggle(value: s.animations, onChanged: s.setAnimations),
                  ),
                  SettingRow(
                    icon: Icons.vibration_rounded,
                    title: 'Вибрация',
                    subtitle: 'Отклик при прокрутке и нажатиях',
                    trailing: GlassToggle(value: s.haptics, onChanged: s.setHaptics),
                  ),
                ]),
              ),
              const SectionTitle('Данные'),
              Glass(
                padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                child: SettingRow(
                  icon: Icons.file_open_rounded,
                  title: 'Импорт CSV',
                  subtitle: 'Записи стелек и разметка шагов',
                  trailing: Icon(Icons.chevron_right_rounded, color: p.text3),
                  onTap: () => pushScreen(context, const ImportScreen(pushed: true)),
                ),
              ),
              const SectionTitle('Тема'),
              Segmented(
                items: const ['Авто', 'Светлая', 'Тёмная'],
                index: s.themeMode.index,
                onChanged: (i) => s.setTheme(AppThemeMode.values[i]),
              ),
              const SectionTitle('О приложении'),
              Glass(
                child: Row(children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Palette.violet, Palette.limeDeep],
                      ),
                      boxShadow: [BoxShadow(color: Palette.violet.withValues(alpha: .3), blurRadius: 14, offset: const Offset(0, 6))],
                    ),
                    child: const Icon(Icons.do_not_step_rounded, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('SMART INSOLE', style: p.n(20)),
                      const SizedBox(height: 2),
                      Text('Умная стелька', style: p.t(13, c: p.text2, w: FontWeight.w500)),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: p.dark ? Palette.lime : p.pillTop,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text('v$appVersion', style: p.n(15, c: p.dark ? const Color(0xFF121214) : p.pillText)),
                    ),
                    const SizedBox(height: 5),
                    Text('сборка $appBuild', style: p.t(11.5, c: p.text3)),
                  ]),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sliderBlock(Palette p, String title, String value, Widget slider, String hint) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(title, style: p.t(14.5, w: FontWeight.w700))),
            Text(value, style: p.n(18)),
          ]),
          slider,
          Text(hint, style: p.t(11.5, c: p.text3)),
        ],
      );
}

String _stepsWord(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return '$n шаг';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return '$n шага';
  return '$n шагов';
}
