import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'liquid_glass.dart';
import 'theme.dart';

/// Стеклянная панель: размытие фона, градиент, светлая кромка и блик.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 26,
    this.padding = const EdgeInsets.all(16),
    this.blur = 26,
    this.tint,
    this.width,
    this.height,
    this.backdrop = false,
    this.liquid = false,
  });

  /// Liquid Glass: настоящее преломление фона (iOS/Android), в браузере —
  /// усиленное размытие со световой кромкой.
  final bool liquid;

  /// Настоящее размытие фона (дорого — только для плавающих панелей).
  final bool backdrop;
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final Color? tint;
  final double? width, height;

  Widget _maybeBlur(Widget child) => backdrop
      ? BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: child,
        )
      : child;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final br = BorderRadius.circular(radius);
    if (liquid) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: br,
          boxShadow: [BoxShadow(color: p.shadow, blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: LiquidGlass(
          radius: radius,
          tint: tint,
          refraction: math.min(radius, 22),
          bezel: math.min(radius * .8, 18),
          child: Padding(padding: padding, child: child),
        ),
      );
    }
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [BoxShadow(color: p.shadow, blurRadius: 30, offset: const Offset(0, 12))],
      ),
      child: ClipRRect(
        borderRadius: br,
        child: _maybeBlur(
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: br,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(tint ?? Colors.transparent, p.glassTop),
                  Color.alphaBlend(
                    (tint ?? Colors.transparent).withValues(alpha: (tint?.a ?? 0) * .5),
                    backdrop ? p.glassBottom : p.glassBottomSolid,
                  ),
                ],
              ),
              border: Border.all(color: p.glassBorder, width: 1),
            ),
            child: Stack(
              children: [
                // Внутренний блик сверху
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 40,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [p.glassHighlight, p.glassHighlight.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(padding: padding, child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Нажимаемый элемент с пружинным «проседанием».
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.scale = .96, this.haptic = true});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final bool haptic;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) AppScope.read(context).haptic();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? (widget.scale > 1 ? 160 : 90) : 420),
        curve: _down ? (widget.scale > 1 ? Curves.easeOutBack : Curves.easeOut) : Curves.elasticOut,
        child: widget.child,
      ),
    );
  }
}

/// Тёмная (в тёмной теме — светлая) «таблетка»-кнопка.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.expand = false,
    this.light = false,
    this.height = 52,
    this.accent,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool expand;
  final bool light; // стеклянная вместо тёмной
  final double height;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final fg = light ? p.text : (accent != null ? const Color(0xFF121214) : p.pillText);
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 8)],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: p.t(15, c: fg, w: FontWeight.w700),
          ),
        ),
      ],
    );
    final Widget body = light
        ? Glass(
            liquid: true,
            radius: height / 2,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            height: height,
            child: Center(child: content),
          )
        : Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height / 2),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: accent != null ? [accent!, Color.lerp(accent!, Colors.black, .12)!] : [p.pillTop, p.pillBottom],
              ),
              boxShadow: [BoxShadow(color: p.shadow, blurRadius: 18, offset: const Offset(0, 8))],
              border: Border.all(color: Colors.white.withValues(alpha: p.dark ? .5 : .08)),
            ),
            child: Center(child: content),
          );
    return Opacity(
      opacity: onTap == null ? .45 : 1,
      child: Pressable(onTap: onTap, scale: light ? 1.06 : .96, child: body),
    );
  }
}

/// Круглая стеклянная иконка-кнопка.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.icon, this.onTap, this.size = 44});
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      scale: 1.14,
      child: Glass(
        liquid: true,
        radius: size / 2,
        width: size,
        height: size,
        padding: EdgeInsets.zero,
        child: Center(
          child: Icon(icon, size: size * .45, color: context.pal.text),
        ),
      ),
    );
  }
}

/// Анимированный фон: плавающие цветные пятна + еле заметная точечная сетка.
class BlobBackground extends StatefulWidget {
  const BlobBackground({super.key, required this.animate});
  final bool animate;
  @override
  State<BlobBackground> createState() => _BlobBackgroundState();
}

class _BlobBackgroundState extends State<BlobBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 28));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didUpdateWidget(BlobBackground old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_c.isAnimating) _c.repeat();
    if (!widget.animate) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return RepaintBoundary(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        color: p.bg,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _BlobPainter(_c.value, p),
            size: Size.infinite,
            child: RepaintBoundary(
              child: CustomPaint(painter: _DotsPainter(p), size: Size.infinite),
            ),
          ),
        ),
      ),
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.t, this.p);
  final double t;
  final Palette p;

  @override
  void paint(Canvas canvas, Size s) {
    final a = t * 2 * math.pi;
    final r = math.max(s.width, s.height);
    final blobs = [
      (Offset(s.width * (.15 + .12 * math.sin(a)), s.height * (.12 + .06 * math.cos(a * 2))), r * .55, p.blobs[0]),
      (Offset(s.width * (.95 + .1 * math.cos(a)), s.height * (.38 + .1 * math.sin(a))), r * .5, p.blobs[1]),
      (Offset(s.width * (.3 + .15 * math.sin(a + 2)), s.height * (.92 + .05 * math.cos(a))), r * .5, p.blobs[2]),
    ];
    for (final (c, rad, col) in blobs) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            col.withValues(alpha: p.dark ? .42 : .55),
            col.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: rad));
      canvas.drawCircle(c, rad, paint);
    }
  }

  @override
  bool shouldRepaint(_BlobPainter o) => o.t != t || o.p != p;
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.p);
  final Palette p;
  @override
  void paint(Canvas canvas, Size s) {
    // Точечная сетка в духе Nothing
    final dot = Paint()..color = p.text.withValues(alpha: p.dark ? .05 : .045);
    const step = 18.0;
    for (double y = 9; y < s.height; y += step) {
      for (double x = 9; x < s.width; x += step) {
        canvas.drawCircle(Offset(x, y), .9, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter o) => o.p != p;
}
