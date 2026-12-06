import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Загрузка шейдера Liquid Glass.
///
/// Настоящее преломление работает там, где есть фильтр фона шейдером
/// (Impeller: iOS и Android). В браузере и на старых движках автоматически
/// используется запасной вариант: размытие + насыщенность + световая кромка.
class LiquidGlassShader {
  LiquidGlassShader._();
  static ui.FragmentProgram? _program;
  static bool _started = false;

  /// true, когда шейдер загружен и можно рисовать настоящее стекло.
  static final ValueNotifier<bool> ready = ValueNotifier(false);

  /// Выключатель (например, из настроек или для слабых телефонов).
  static final ValueNotifier<bool> enabled = ValueNotifier(true);

  static bool get supported {
    if (kIsWeb) return false;
    try {
      return ui.ImageFilter.isShaderFilterSupported;
    } catch (_) {
      return false;
    }
  }

  static Future<void> init() async {
    if (_started) return;
    _started = true;
    if (!supported) return;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
      ready.value = true;
    } catch (e) {
      debugPrint('Liquid Glass: шейдер не загрузился, использую размытие ($e)');
    }
  }
}

/// Стекло в духе Apple Liquid Glass.
///
/// [radius] — скругление, [blur] — размытие фона, [refraction] — насколько
/// сильно кромка «гнёт» фон, [bezel] — ширина преломляющей кромки.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.radius = 26,
    this.blur = 6,
    this.refraction = 22,
    this.bezel = 18,
    this.dispersion = .5,
    this.tint,
    this.fallbackBlur = 22,
    this.brightness,
    this.shader = true,
  });

  /// false — всегда размытие (например, для стекла внутри другого стекла).
  final bool shader;

  /// Осветление фона шейдером (по умолчанию зависит от темы).
  final double? brightness;

  final Widget child;
  final double radius, blur, refraction, bezel, dispersion, fallbackBlur;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final br = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: br,
      child: ValueListenableBuilder<bool>(
        valueListenable: LiquidGlassShader.ready,
        builder: (context, ready, _) => ValueListenableBuilder<bool>(
          valueListenable: LiquidGlassShader.enabled,
          builder: (context, on, _) {
            final real = shader && ready && on && LiquidGlassShader._program != null;
            final body = CustomPaint(
              foregroundPainter: _RimPainter(radius: radius, dark: p.dark, strong: !real),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: real
                        // Шейдер уже осветлил фон — подкраска еле заметная
                        ? [p.glassHighlight.withValues(alpha: p.dark ? .06 : .22), Colors.transparent]
                        : [p.glassTop, p.glassBottom],
                  ),
                ),
                child: child,
              ),
            );
            if (real) {
              return _LiquidBackdrop(
                program: LiquidGlassShader._program!,
                radius: radius,
                blur: blur,
                refraction: refraction,
                bezel: bezel,
                dispersion: dispersion,
                tint: tint ?? (p.dark ? const Color(0x1F000000) : const Color(0x14FFFFFF)),
                bright: brightness ?? (p.dark ? -.06 : .16),
                view: _viewSize(context),
                child: body,
              );
            }
            return BackdropFilter(
              filter: ui.ImageFilter.compose(
                outer: ColorFilter.matrix(_saturation(1.5)),
                inner: ui.ImageFilter.blur(sigmaX: fallbackBlur, sigmaY: fallbackBlur),
              ),
              child: body,
            );
          },
        ),
      ),
    );
  }

  static Size _viewSize(BuildContext context) {
    final v = View.of(context);
    return v.physicalSize / v.devicePixelRatio;
  }

  static List<double> _saturation(double s) {
    const lr = .2126, lg = .7152, lb = .0722;
    final a = 1 - s;
    return [
      lr * a + s, lg * a, lb * a, 0, 0, //
      lr * a, lg * a + s, lb * a, 0, 0, //
      lr * a, lg * a, lb * a + s, 0, 0, //
      0, 0, 0, 1, 0,
    ];
  }
}

/// Световая кромка: яркий блик сверху-слева, отражение снизу-справа.
class _RimPainter extends CustomPainter {
  _RimPainter({required this.radius, required this.dark, required this.strong});
  final double radius;
  final bool dark, strong;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius((Offset.zero & size).deflate(.6), Radius.circular(radius));
    final hi = dark ? .55 : .95;
    final k = strong ? 1.0 : .55;
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: hi * k),
            Colors.white.withValues(alpha: .08 * k),
            Colors.white.withValues(alpha: .04 * k),
            Colors.white.withValues(alpha: hi * .6 * k),
          ],
          stops: const [0, .35, .65, 1],
        ).createShader(Offset.zero & size),
    );
    if (strong) {
      // Внутреннее свечение у кромки — имитация толщины стекла
      final inner = RRect.fromRectAndRadius((Offset.zero & size).deflate(3), Radius.circular(radius - 3));
      canvas.drawRRect(
        inner,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
          ..color = Colors.white.withValues(alpha: dark ? .05 : .22),
      );
    }
  }

  @override
  bool shouldRepaint(_RimPainter o) => o.radius != radius || o.dark != dark || o.strong != strong;
}

class _LiquidBackdrop extends SingleChildRenderObjectWidget {
  const _LiquidBackdrop({
    required this.program,
    required this.radius,
    required this.blur,
    required this.refraction,
    required this.bezel,
    required this.dispersion,
    required this.tint,
    required this.bright,
    required this.view,
    super.child,
  });
  final ui.FragmentProgram program;
  final double radius, blur, refraction, bezel, dispersion, bright;
  final Size view; // размер экрана, логические px
  final Color tint;

  @override
  _RenderLiquid createRenderObject(BuildContext context) => _RenderLiquid(this);

  @override
  void updateRenderObject(BuildContext context, _RenderLiquid ro) => ro.config = this;
}

class _RenderLiquid extends RenderProxyBox {
  _RenderLiquid(this._cfg);

  _LiquidBackdrop _cfg;
  set config(_LiquidBackdrop c) {
    _cfg = c;
    markNeedsPaint();
  }

  final LayerHandle<BackdropFilterLayer> _layer = LayerHandle<BackdropFilterLayer>();
  ui.FragmentShader? _shader;
  Rect? _lastRect;
  bool _watching = false;

  @override
  bool get alwaysNeedsCompositing => child != null;

  /// Прямоугольник в координатах экрана (логические px).
  Rect _globalRect() => MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final g = _globalRect();
    _lastRect = g;
    // Масштаб (например, при «проседании» кнопки) учитываем в радиусе
    final scale = size.width > 0 ? g.width / size.width : 1.0;
    final s = _shader ??= _cfg.program.fragmentShader();
    final view = _cfg.view;
    var i = 2; // 0..1 — uSize, его выставляет движок
    s
      ..setFloat(i++, view.width)
      ..setFloat(i++, view.height)
      ..setFloat(i++, g.left)
      ..setFloat(i++, g.top)
      ..setFloat(i++, g.right)
      ..setFloat(i++, g.bottom)
      ..setFloat(i++, _cfg.radius * scale)
      ..setFloat(i++, _cfg.bezel * scale)
      ..setFloat(i++, _cfg.refraction * scale)
      ..setFloat(i++, _cfg.blur)
      ..setFloat(i++, _cfg.dispersion)
      ..setFloat(i++, _cfg.tint.r)
      ..setFloat(i++, _cfg.tint.g)
      ..setFloat(i++, _cfg.tint.b)
      ..setFloat(i++, _cfg.tint.a)
      ..setFloat(i++, _cfg.bright);
    final layer = _layer.layer ??= BackdropFilterLayer();
    layer.filter = ui.ImageFilter.shader(s);
    context.pushLayer(layer, super.paint, offset);
    _watch();
  }

  // Если панель сдвинулась без перерисовки (прокрутка, анимация перехода),
  // перерисовываем, чтобы форма линзы совпадала с панелью.
  void _watch() {
    if (_watching) return;
    _watching = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _watching = false;
      if (!attached || !hasSize) return;
      if (_globalRect() != _lastRect) {
        markNeedsPaint();
      } else {
        _watch();
      }
    });
  }

  @override
  void dispose() {
    _layer.layer = null;
    _shader?.dispose();
    super.dispose();
  }
}
