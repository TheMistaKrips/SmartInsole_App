import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'liquid_glass.dart';
import 'theme.dart';

/// Переход между экранами: новый экран мягко «проявляется» из чуть
/// уменьшенного состояния, а старый в это время уходит вглубь и гаснет.
/// Затухания почти не перекрываются, поэтому экраны не просвечивают
/// друг сквозь друга.
Future<T?> pushScreen<T>(BuildContext context, Widget screen) {
  return Navigator.of(context).push<T>(PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 460),
    reverseTransitionDuration: const Duration(milliseconds: 340),
    pageBuilder: (_, _, _) => screen,
    transitionsBuilder: (_, a, sa, child) => screenTransition(a, sa, child),
  ));
}

/// Общая анимация входа/выхода экрана (её же использует полноэкранная карта стоп).
Widget screenTransition(Animation<double> a, Animation<double> sa, Widget child) {
  // Входящий экран
  final inFade = CurvedAnimation(parent: a, curve: const Interval(.22, 1, curve: Curves.easeOut), reverseCurve: const Interval(.3, 1, curve: Curves.easeIn));
  final inScale = CurvedAnimation(parent: a, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
  // Уходящий экран (когда поверх открывают следующий)
  final outFade = CurvedAnimation(parent: sa, curve: const Interval(0, .45, curve: Curves.easeOut));
  final outScale = CurvedAnimation(parent: sa, curve: Curves.easeOutCubic);
  return FadeTransition(
    opacity: Tween(begin: 1.0, end: 0.0).animate(outFade),
    child: ScaleTransition(
      scale: Tween(begin: 1.0, end: .95).animate(outScale),
      child: FadeTransition(
        opacity: inFade,
        child: ScaleTransition(
          scale: Tween(begin: .94, end: 1.0).animate(inScale),
          child: child,
        ),
      ),
    ),
  );
}

/// Каркас вложенного экрана: заголовок с кнопкой «назад» и прокручиваемое содержимое.
class ScreenScaffold extends StatelessWidget {
  const ScreenScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.trailing,
    this.bottom,
    this.scroll = true,
    this.back = true,
  });
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final Widget? trailing;
  final Widget? bottom;
  final bool scroll;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Row(children: [
        if (back) ...[
          GlassIconButton(icon: Icons.arrow_back_ios_new_rounded, onTap: () => Navigator.of(context).maybePop()),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(26, w: FontWeight.w800, ls: -0.8)),
            if (subtitle != null)
              Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(13, c: p.text2, w: FontWeight.w500)),
          ]),
        ),
        ?trailing,
      ]),
    );
    final body = scroll
        ? ListView(
            padding: EdgeInsets.fromLTRB(20, 4, 20, bottom == null ? 40 : 110),
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            children: children,
          )
        : Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), child: Column(children: children));
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Stack(children: [
              Column(children: [header, Expanded(child: body)]),
              if (bottom != null)
                Positioned(left: 20, right: 20, bottom: MediaQuery.paddingOf(context).bottom + 16, child: bottom!),
            ]),
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Row(children: [
        Expanded(child: Text(text.toUpperCase(), style: p.t(11.5, c: p.text3, w: FontWeight.w800, ls: 1.4))),
        ?trailing,
      ]),
    );
  }
}

/// Плитка с числом (шрифт Doto) и подписью.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.unit, this.accent, this.onTap});
  final String label;
  final String value;
  final String? unit;
  final Color? accent;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Pressable(
      onTap: onTap,
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (accent != null) ...[
              Container(width: 7, height: 7, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
              const SizedBox(width: 6),
            ],
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: p.t(12, c: p.text2))),
          ]),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (c, a) => FadeTransition(
                    opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .3), end: Offset.zero).animate(a), child: c)),
                child: Text(value, key: ValueKey(value), style: p.n(30)),
              ),
              if (unit != null) ...[
                const SizedBox(width: 4),
                Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(unit!, style: p.t(12, c: p.text2))),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Сегментированный переключатель со скользящей таблеткой.
class Segmented extends StatelessWidget {
  const Segmented({super.key, required this.items, required this.index, required this.onChanged, this.height = 40});
  final List<String> items;
  final int index;
  final ValueChanged<int> onChanged;
  final double height;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Glass(
      radius: height / 2 + 4,
      padding: const EdgeInsets.all(4),
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth / items.length;
        return SizedBox(
          height: height,
          child: Stack(children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutBack,
              left: w * index,
              width: w,
              top: 0,
              bottom: 0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(height / 2),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFFFFFFF), Color(0xFFF0F0F4)],
                  ),
                  boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 4))],
                ),
              ),
            ),
            Row(children: [
              for (int i = 0; i < items.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(i),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 250),
                        style: p.t(13.5, c: i == index ? const Color(0xFF121214) : p.text2, w: FontWeight.w700),
                        child: Text(items[i], maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        );
      }),
    );
  }
}

/// Маленькая «капсула»-фильтр.
class ChipPill extends StatelessWidget {
  const ChipPill({super.key, required this.label, this.selected = false, this.onTap, this.color});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: selected ? (color ?? p.pillTop) : p.glassTop,
          border: Border.all(color: selected ? Colors.transparent : p.glassBorder),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (color != null && !selected) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
          ],
          Text(label,
              style: p.t(12.5,
                  w: FontWeight.w700,
                  c: selected ? (color != null ? Colors.white : p.pillText) : p.text)),
        ]),
      ),
    );
  }
}

/// Переключатель в стиле iOS с лаймовым акцентом.
class GlassToggle extends StatelessWidget {
  const GlassToggle({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Pressable(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: 50,
        height: 30,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: value ? (p.dark ? Palette.lime : p.pillTop) : p.track,
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutBack,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value && !p.dark ? Palette.lime : Colors.white,
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
            ),
          ),
        ),
      ),
    );
  }
}

/// Полоса баланса Л/П.
class BalanceBar extends StatelessWidget {
  const BalanceBar({super.key, required this.left});
  final double left;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final l = (left * 100).round();
    return Column(children: [
      Row(children: [
        Text('Л', style: p.t(12, c: p.text2, w: FontWeight.w800)),
        const SizedBox(width: 6),
        Text('$l', style: p.n(22)),
        Text('%', style: p.t(12, c: p.text2)),
        const Spacer(),
        Text('Баланс', style: p.t(12, c: p.text3)),
        const Spacer(),
        Text('${100 - l}', style: p.n(22)),
        Text('%', style: p.t(12, c: p.text2)),
        const SizedBox(width: 6),
        Text('П', style: p.t(12, c: p.text2, w: FontWeight.w800)),
      ]),
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, c) {
        return SizedBox(
          height: 10,
          child: Stack(children: [
            Container(decoration: BoxDecoration(color: p.track, borderRadius: BorderRadius.circular(5))),
            AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              width: c.maxWidth * left.clamp(0.02, 0.98),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                gradient: const LinearGradient(colors: [Palette.violet, Palette.limeDeep]),
              ),
            ),
            Positioned(
              left: c.maxWidth / 2 - 1,
              top: 0,
              bottom: 0,
              child: Container(width: 2, color: p.text.withValues(alpha: .35)),
            ),
          ]),
        );
      }),
    ]);
  }
}

/// Строка настройки: заголовок, подпись и элемент справа.
class SettingRow extends StatelessWidget {
  const SettingRow({super.key, required this.title, this.subtitle, this.trailing, this.onTap, this.icon});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Pressable(
      onTap: onTap,
      scale: .98,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          if (icon != null) ...[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: p.track, borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, size: 18, color: p.text),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: p.t(15, w: FontWeight.w700)),
              if (subtitle != null) Text(subtitle!, style: p.t(12.5, c: p.text2, w: FontWeight.w500)),
            ]),
          ),
          ?trailing,
        ]),
      ),
    );
  }
}

String fmtDuration(double sec) {
  final s = sec.round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

const monthsGen = [
  'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
  'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря',
];
const monthsNom = [
  'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь',
  'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь',
];

String fmtDate(DateTime d) => '${d.day} ${monthsGen[d.month - 1]}, '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Слайдер в стиле стекла.
///
/// Пока палец на слайдере, ползунок увеличивается и становится
/// Liquid Glass (сквозь него видно преломлённую полосу); после
/// отпускания — снова белый.
class GlassSlider extends StatefulWidget {
  const GlassSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.onChangeEnd,
  });
  final double value, min, max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _GlassSliderState extends State<GlassSlider> {
  static const _thumb = 26.0;
  bool _active = false;

  void _setActive(bool v) {
    if (_active != v) setState(() => _active = v);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final min = widget.min, max = widget.max, divisions = widget.divisions;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      double fromDx(double dx) {
        var v = min + (dx / w).clamp(0.0, 1.0) * (max - min);
        if (divisions != null) {
          final st = (max - min) / divisions;
          v = min + ((v - min) / st).round() * st;
        }
        return v;
      }

      final f = ((widget.value - min) / (max - min)).clamp(0.0, 1.0);
      // Listener не спорит с жестами: состояние «нажат» точно следует за пальцем.
      return Listener(
        onPointerDown: (_) => _setActive(true),
        onPointerUp: (_) => _setActive(false),
        onPointerCancel: (_) => _setActive(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => widget.onChanged(fromDx(d.localPosition.dx)),
          onTapUp: (d) => widget.onChangeEnd?.call(fromDx(d.localPosition.dx)),
          onHorizontalDragStart: (d) => widget.onChanged(fromDx(d.localPosition.dx)),
          onHorizontalDragUpdate: (d) => widget.onChanged(fromDx(d.localPosition.dx)),
          onHorizontalDragEnd: (_) => widget.onChangeEnd?.call(widget.value),
          child: SizedBox(
            height: 34,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
              Container(height: 8, decoration: BoxDecoration(color: p.track, borderRadius: BorderRadius.circular(4))),
              Container(
                height: 8,
                width: w * f,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: const LinearGradient(colors: [Palette.violet, Palette.limeDeep]),
                ),
              ),
              Positioned(
                left: (w - _thumb) * f,
                child: AnimatedScale(
                  scale: _active ? 1.55 : 1,
                  duration: Duration(milliseconds: _active ? 180 : 420),
                  curve: _active ? Curves.easeOutBack : Curves.elasticOut,
                  child: _Thumb(active: _active, size: _thumb),
                ),
              ),
            ]),
          ),
        ),
      );
    });
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.active, required this.size});
  final bool active;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(active ? 0x22000000 : 0x33000000),
            blurRadius: active ? 14 : 8,
            offset: Offset(0, active ? 5 : 3),
          ),
        ],
      ),
      child: Stack(children: [
        // Стекло под белой «крышкой»: при нажатии крышка тает и видно линзу.
        Positioned.fill(
          child: LiquidGlass(
            radius: size / 2,
            refraction: size * .4,
            bezel: size * .38,
            blur: 2,
            child: const SizedBox.expand(),
          ),
        ),
        Positioned.fill(
          child: AnimatedOpacity(
            opacity: active ? 0 : 1,
            duration: Duration(milliseconds: active ? 140 : 260),
            curve: Curves.easeOut,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                border: Border.all(color: p.glassBorder),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
