import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'screens/history.dart';
import 'screens/live.dart';
import 'screens/onboarding.dart';
import 'screens/settings.dart';
import 'ui/glass.dart';
import 'ui/liquid_glass.dart';
import 'ui/splash.dart';
import 'ui/tab_bar.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LiquidGlassShader.init();
  // Шрифты лежат в assets/google_fonts — приложение работает и без интернета.
  GoogleFonts.config.allowRuntimeFetching = false;
  final state = AppState()..init();
  runApp(SmartInsoleApp(state: state));
}

class SmartInsoleApp extends StatelessWidget {
  const SmartInsoleApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final platformDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
          final dark = switch (state.themeMode) {
            AppThemeMode.auto => platformDark,
            AppThemeMode.light => false,
            AppThemeMode.dark => true,
          };
          final pal = dark ? Palette.darkP : Palette.light;
          return PaletteScope(
            palette: pal,
            child: MaterialApp(
              title: 'Smart Insole',
              debugShowCheckedModeBanner: false,
              theme: pal.theme,
              builder: (context, child) => PaletteScope(
                palette: pal,
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
                  child: Stack(children: [
                    Positioned.fill(child: BlobBackground(animate: state.animations)),
                    Positioned.fill(child: child ?? const SizedBox()),
                  ]),
                ),
              ),
              home: const RootGate(),
            ),
          );
        },
      ),
    );
  }
}

/// Показывает анимированный вход, загрузку, онбординг или основное приложение.
class RootGate extends StatefulWidget {
  const RootGate({super.key});
  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> {
  bool _splashDone = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    // Анимация входа отключается вместе с остальными анимациями в настройках.
    if (!_splashDone && s.ready && !s.animations) _splashDone = true;
    Widget child;
    if (!_splashDone) {
      child = SplashAnimation(
        key: const ValueKey('splash'),
        onDone: () => setState(() => _splashDone = true),
      );
    } else if (!s.ready) {
      child = Center(
        key: const ValueKey('load'),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('SMART', style: p.n(44)),
          Text('INSOLE', style: p.n(44, c: p.accent)),
          const SizedBox(height: 18),
          SizedBox(width: 120, child: LinearProgressIndicator(minHeight: 3, color: p.text, backgroundColor: p.track)),
        ]),
      );
    } else if (!s.onboarded) {
      child = const OnboardingScreen(key: ValueKey('onb'));
    } else {
      child = const HomeShell(key: ValueKey('home'));
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 700),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(a), child: c),
        ),
        child: child,
      ),
    );
  }
}

/// Основной экран с нижним «жидким» меню.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final TabPosition _pos = TabPosition(0);
  final GlobalKey<LiquidTabBarState> _bar = GlobalKey();

  static const _items = [
    TabItem(Icons.sensors_rounded, 'Live'),
    TabItem(Icons.layers_rounded, 'История'),
    TabItem(Icons.tune_rounded, 'Настройки'),
  ];

  void go(int i) {
    _bar.currentState?.animateTo(i);
    setState(() => _tab = i);
  }

  @override
  void initState() {
    super.initState();
    AppScope.read(context).onTabRequest = go;
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      LiveScreen(onOpenHistory: () => go(1)),
      const HistoryScreen(),
      const SettingsScreen(),
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(children: [
        // Экраны перетекают вслед за каплей меню
        AnimatedBuilder(
          animation: _pos,
          builder: (context, _) {
            final p = _pos.value;
            return Stack(children: [
              for (int i = 0; i < pages.length; i++) _TabPage(index: i, pos: p, active: i == _tab, child: pages[i]),
            ]);
          },
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: MediaQuery.paddingOf(context).bottom + 14,
          child: LiquidTabBar(
            key: _bar,
            items: _items,
            position: _pos,
            onChanged: (i) => setState(() => _tab = i),
          ),
        ),
      ]),
    );
  }
}

class _TabPage extends StatelessWidget {
  const _TabPage({required this.index, required this.pos, required this.active, required this.child});
  final int index;
  final double pos;
  final bool active;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final d = pos - index;
    final a = (1 - d.abs()).clamp(0.0, 1.0);
    final visible = a > 0.001;
    Widget w = TickerMode(enabled: visible, child: child);
    if (visible && a < 1) {
      w = Opacity(
        opacity: Curves.easeIn.transform(a),
        child: Transform.translate(
          offset: Offset(-d * 46, 0),
          child: Transform.scale(scale: .965 + .035 * a, child: w),
        ),
      );
    }
    return Offstage(
      offstage: !visible,
      child: IgnorePointer(ignoring: !active, child: w),
    );
  }
}
