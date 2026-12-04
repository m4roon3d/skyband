import 'package:material_ui/material_ui.dart';

/// One skyband theme: interface colours plus the globe's own palette.
class SkyPalette {
  const SkyPalette({
    required this.id,
    required this.name,
    required this.blurb,
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.raised,
    required this.nav,
    required this.accent,
    required this.onAccent,
    required this.accent2,
    required this.gold,
    required this.sky,
    required this.rose,
    required this.text,
    required this.muted,
    required this.soft,
    required this.lineBase,
    required this.ocean1,
    required this.ocean2,
    required this.rim,
    required this.land,
    required this.night,
    required this.nightOpacity,
    required this.stars,
    required this.artTint,
  });

  final String id;
  final String name;
  final String blurb;
  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color raised;
  final Color nav;
  final Color accent;
  final Color onAccent;
  final Color accent2;
  final Color gold;
  final Color sky;
  final Color rose;
  final Color text;
  final Color muted;
  final Color soft;
  final Color lineBase;
  final Color ocean1;
  final Color ocean2;
  final Color rim;
  final Color land;
  final Color night;
  final double nightOpacity;
  final bool stars;
  final Color artTint;

  Color get line => lineBase.withValues(alpha: 0.08);
  Color get lineStrong => lineBase.withValues(alpha: 0.14);
  bool get isDark => brightness == Brightness.dark;

  /// Station dots and signal bars: strong → good → fair → weak.
  Color signal(int pct) => pct >= 88
      ? accent2
      : pct >= 72
          ? sky
          : pct >= 52
              ? gold
              : rose;
}

const midnight = SkyPalette(
  id: 'midnight',
  name: 'Midnight',
  blurb: 'The original. Deep navy, ember orange',
  brightness: Brightness.dark,
  bg: Color(0xFF070B12),
  surface: Color(0xFF0E1521),
  raised: Color(0xFF151E2D),
  nav: Color(0xFF0B111B),
  accent: Color(0xFFFF7A18),
  onAccent: Color(0xFF070B12),
  accent2: Color(0xFF2EE59D),
  gold: Color(0xFFFBBF24),
  sky: Color(0xFF38BDF8),
  rose: Color(0xFFFB7185),
  text: Color(0xFFE2E8F0),
  muted: Color(0xFF94A3B8),
  soft: Color(0xFFCBD5E1),
  lineBase: Color(0xFFFFFFFF),
  ocean1: Color(0xFF16243A),
  ocean2: Color(0xFF0A121F),
  rim: Color(0xFF2A3A55),
  land: Color(0xFF2C4163),
  night: Color(0xFF020409),
  nightOpacity: 0.36,
  stars: true,
  artTint: Color(0xFF3A1A06),
);

const daylight = SkyPalette(
  id: 'daylight',
  name: 'Daylight',
  blurb: 'Paper light for bright rooms',
  brightness: Brightness.light,
  bg: Color(0xFFF4F1EA),
  surface: Color(0xFFFFFFFF),
  raised: Color(0xFFEFE9DF),
  nav: Color(0xFFFBF9F5),
  accent: Color(0xFFB84508),
  onAccent: Color(0xFFFFFFFF),
  accent2: Color(0xFF0C7A54),
  gold: Color(0xFFA8660D),
  sky: Color(0xFF1F6FB2),
  rose: Color(0xFFC2334D),
  text: Color(0xFF14181F),
  muted: Color(0xFF5A6270),
  soft: Color(0xFF3A414C),
  lineBase: Color(0xFF14181F),
  ocean1: Color(0xFFD9E8F3),
  ocean2: Color(0xFFB8D0E4),
  rim: Color(0xFF9FB8CF),
  land: Color(0xFFFBF8F1),
  night: Color(0xFF1B2A44),
  nightOpacity: 0.16,
  stars: false,
  artTint: Color(0xFFFDE3CF),
);

const aurora = SkyPalette(
  id: 'aurora',
  name: 'Aurora',
  blurb: 'Teal and violet, northern-lights calm',
  brightness: Brightness.dark,
  bg: Color(0xFF040C0F),
  surface: Color(0xFF0B1A1D),
  raised: Color(0xFF11272A),
  nav: Color(0xFF071316),
  accent: Color(0xFF3EE6C1),
  onAccent: Color(0xFF04201A),
  accent2: Color(0xFFA78BFA),
  gold: Color(0xFFF0ABFC),
  sky: Color(0xFF67E8F9),
  rose: Color(0xFFFB7185),
  text: Color(0xFFE4F5F1),
  muted: Color(0xFF8FB3AD),
  soft: Color(0xFFC2DCD7),
  lineBase: Color(0xFFE4F5F1),
  ocean1: Color(0xFF0F3134),
  ocean2: Color(0xFF061417),
  rim: Color(0xFF1F5552),
  land: Color(0xFF1B4A48),
  night: Color(0xFF01060A),
  nightOpacity: 0.36,
  stars: true,
  artTint: Color(0xFF0F3B36),
);

const saffron = SkyPalette(
  id: 'saffron',
  name: 'Saffron',
  blurb: 'Marigold and ember, Indian dusk',
  brightness: Brightness.dark,
  bg: Color(0xFF140806),
  surface: Color(0xFF21100B),
  raised: Color(0xFF2D1710),
  nav: Color(0xFF1A0B07),
  accent: Color(0xFFFFB020),
  onAccent: Color(0xFF2A1200),
  accent2: Color(0xFFFF6B6B),
  gold: Color(0xFFFCD34D),
  sky: Color(0xFFFB923C),
  rose: Color(0xFFFF8FA3),
  text: Color(0xFFFBE9DC),
  muted: Color(0xFFC9A592),
  soft: Color(0xFFECD0BF),
  lineBase: Color(0xFFFBE9DC),
  ocean1: Color(0xFF3B1A10),
  ocean2: Color(0xFF1B0A06),
  rim: Color(0xFF6B3220),
  land: Color(0xFF6A3322),
  night: Color(0xFF0A0302),
  nightOpacity: 0.38,
  stars: true,
  artTint: Color(0xFF4A2208),
);

const List<SkyPalette> palettes = [midnight, daylight, aurora, saffron];

SkyPalette paletteById(String id) => palettes.firstWhere((p) => p.id == id, orElse: () => midnight);

/// The five app fonts from the web app, mapped to fonts every Android phone has.
class FontChoice {
  const FontChoice(this.id, this.label, this.family);
  final String id;
  final String label;
  final String? family;
}

const List<FontChoice> fontChoices = [
  FontChoice('modern', 'Modern', null),
  FontChoice('editorial', 'Editorial', 'serif'),
  FontChoice('clean', 'Clean', 'sans-serif-light'),
  FontChoice('studio', 'Studio', 'sans-serif-condensed'),
  FontChoice('mono', 'Mono', 'monospace'),
];

FontChoice fontById(String id) => fontChoices.firstWhere((f) => f.id == id, orElse: () => fontChoices.first);

ThemeData buildTheme(SkyPalette p, FontChoice font) {
  final scheme = ColorScheme.fromSeed(
    seedColor: p.accent,
    brightness: p.brightness,
    primary: p.accent,
    onPrimary: p.onAccent,
    secondary: p.accent2,
    surface: p.surface,
    onSurface: p.text,
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: font.family,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    dividerColor: p.line,
    appBarTheme: AppBarTheme(backgroundColor: p.bg, foregroundColor: p.text, elevation: 0, centerTitle: false),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.nav,
      indicatorColor: p.accent.withValues(alpha: 0.18),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? p.accent : p.muted)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 11.5,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600,
          color: s.contains(WidgetState.selected) ? p.accent : p.muted)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.raised,
      selectedColor: p.accent.withValues(alpha: 0.22),
      side: BorderSide(color: p.line),
      labelStyle: TextStyle(fontSize: 12.5, color: p.text),
      shape: const StadiumBorder(),
    ),
    snackBarTheme: SnackBarThemeData(backgroundColor: p.raised, contentTextStyle: TextStyle(color: p.text), behavior: SnackBarBehavior.floating),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.surface, showDragHandle: true),
    sliderTheme: SliderThemeData(activeTrackColor: p.sky, thumbColor: p.text, inactiveTrackColor: p.line),
  );
}
