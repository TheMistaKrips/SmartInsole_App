import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Палитра приложения (Nothing + Apple + стекло). Две версии: светлая и тёмная.
class Palette {
  const Palette._({
    required this.dark,
    required this.bg,
    required this.text,
    required this.text2,
    required this.text3,
    required this.glassTop,
    required this.glassBottom,
    required this.glassBottomSolid,
    required this.glassBorder,
    required this.glassHighlight,
    required this.pillTop,
    required this.pillBottom,
    required this.pillText,
    required this.pillText2,
    required this.track,
    required this.grid,
    required this.blobs,
    required this.dotOff,
    required this.shadow,
  });

  final bool dark;
  final Color bg, text, text2, text3;
  final Color glassTop, glassBottom, glassBottomSolid, glassBorder, glassHighlight;
  final Color pillTop, pillBottom, pillText, pillText2;
  final Color track, grid;
  final List<Color> blobs;
  final Color dotOff;
  final Color shadow;

  static const lime = Color(0xFFE6FF8A);
  static const limeDeep = Color(0xFF8BE04E);
  static const violet = Color(0xFF7B61FF);
  static const violetDeep = Color(0xFF5B3FE6);
  static const amber = Color(0xFFFFB88A);
  static const coral = Color(0xFFFF7A6B);
  static const sky = Color(0xFF5AC8FA);

  /// Цвета 8 каналов.
  static const channel = <Color>[
    Color(0xFF7B61FF),
    Color(0xFF34C759),
    Color(0xFFFF9F0A),
    Color(0xFFFF375F),
    Color(0xFF0A84FF),
    Color(0xFFBF5AF2),
    Color(0xFF30B0C7),
    Color(0xFFFFCC00),
  ];

  static Color ch(int i) => channel[i % channel.length];

  static const light = Palette._(
    dark: false,
    bg: Color(0xFFECECEF),
    text: Color(0xFF121214),
    text2: Color(0xFF4A4A52),
    text3: Color(0xFF8A8A94),
    glassTop: Color(0x9EFFFFFF),
    glassBottom: Color(0x29FFFFFF),
    glassBottomSolid: Color(0x47FFFFFF),
    glassBorder: Color(0xB3FFFFFF),
    glassHighlight: Color(0x66FFFFFF),
    pillTop: Color(0xFF2A2A2E),
    pillBottom: Color(0xFF141416),
    pillText: Color(0xFFFFFFFF),
    pillText2: Color(0xA6FFFFFF),
    track: Color(0x14000000),
    grid: Color(0x14121214),
    blobs: [Color(0xFF9BE15D), Color(0xFFA78BFA), Color(0xFFFFB88A)],
    dotOff: Color(0x2E121214),
    shadow: Color(0x1A1A1A2E),
  );

  static const darkP = Palette._(
    dark: true,
    bg: Color(0xFF0A0A0E),
    text: Color(0xFFF4F4F6),
    text2: Color(0xFFB4B4BE),
    text3: Color(0xFF6E6E78),
    glassTop: Color(0x21FFFFFF),
    glassBottom: Color(0x08FFFFFF),
    glassBottomSolid: Color(0x0FFFFFFF),
    glassBorder: Color(0x21FFFFFF),
    glassHighlight: Color(0x14FFFFFF),
    pillTop: Color(0xFFFFFFFF),
    pillBottom: Color(0xFFDCDCE2),
    pillText: Color(0xFF121214),
    pillText2: Color(0x99121214),
    track: Color(0x1FFFFFFF),
    grid: Color(0x14FFFFFF),
    blobs: [Color(0xFF4E8A2A), Color(0xFF5B3FE6), Color(0xFF9A4E2A)],
    dotOff: Color(0x2EFFFFFF),
    shadow: Color(0x66000000),
  );

  /// Акцент для переключателей и «горячих» точек.
  Color get accent => dark ? lime : limeDeep;

  TextStyle t(double size, {FontWeight w = FontWeight.w600, Color? c, double? h, double ls = -0.2}) =>
      GoogleFonts.manrope(fontSize: size, fontWeight: w, color: c ?? text, height: h, letterSpacing: ls);

  /// Точечный шрифт Nothing для чисел.
  TextStyle n(double size, {Color? c, FontWeight w = FontWeight.w700}) =>
      GoogleFonts.doto(fontSize: size, fontWeight: w, color: c ?? text, height: 1.0, letterSpacing: 0);

  ThemeData get theme => ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: Colors.transparent,
        canvasColor: Colors.transparent,
        colorScheme: ColorScheme.fromSeed(
          seedColor: violet,
          brightness: dark ? Brightness.dark : Brightness.light,
        ),
        textTheme: GoogleFonts.manropeTextTheme(dark ? ThemeData.dark().textTheme : ThemeData.light().textTheme),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
      );
}

class PaletteScope extends InheritedWidget {
  const PaletteScope({super.key, required this.palette, required super.child});
  final Palette palette;
  @override
  bool updateShouldNotify(PaletteScope old) => old.palette != palette;
}

extension PaletteX on BuildContext {
  Palette get pal => dependOnInheritedWidgetOfExactType<PaletteScope>()?.palette ?? Palette.light;
}
