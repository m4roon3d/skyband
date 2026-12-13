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

const onyx = SkyPalette(
  id: 'onyx',
  name: 'Onyx',
  blurb: 'True black for OLED, one lime accent',
  brightness: Brightness.dark,
  bg: Color(0xFF000000),
  surface: Color(0xFF0E0E0E),
  raised: Color(0xFF1A1A1A),
  nav: Color(0xFF050505),
  accent: Color(0xFFC8F031),
  onAccent: Color(0xFF0A0A0A),
  accent2: Color(0xFF5EEAD4),
  gold: Color(0xFFFACC15),
  sky: Color(0xFF60A5FA),
  rose: Color(0xFFF87171),
  text: Color(0xFFF5F5F4),
  muted: Color(0xFFA3A3A3),
  soft: Color(0xFFD4D4D4),
  lineBase: Color(0xFFFFFFFF),
  ocean1: Color(0xFF0D0D0D),
  ocean2: Color(0xFF000000),
  rim: Color(0xFF333333),
  land: Color(0xFF282828),
  night: Color(0xFF000000),
  nightOpacity: 0.5,
  stars: true,
  artTint: Color(0xFF2A3308),
);

const mist = SkyPalette(
  id: 'mist',
  name: 'Mist',
  blurb: 'Cool morning light, blue-grey paper',
  brightness: Brightness.light,
  bg: Color(0xFFEDF1F4),
  surface: Color(0xFFFFFFFF),
  raised: Color(0xFFE3E9EE),
  nav: Color(0xFFF7F9FB),
  accent: Color(0xFF0E6A8A),
  onAccent: Color(0xFFFFFFFF),
  accent2: Color(0xFF0F7B5F),
  gold: Color(0xFF9A6A06),
  sky: Color(0xFF2F5FB3),
  rose: Color(0xFFB4304A),
  text: Color(0xFF0F1A24),
  muted: Color(0xFF56636F),
  soft: Color(0xFF33414D),
  lineBase: Color(0xFF0F1A24),
  ocean1: Color(0xFFDCE6EE),
  ocean2: Color(0xFFBFD0DE),
  rim: Color(0xFF9DB2C4),
  land: Color(0xFFFAFBFC),
  night: Color(0xFF1E2B3C),
  nightOpacity: 0.15,
  stars: false,
  artTint: Color(0xFFD3E7EF),
);

const dial = SkyPalette(
  id: 'dial',
  name: 'Dial',
  blurb: 'Valve-radio cream, walnut and rust',
  brightness: Brightness.light,
  bg: Color(0xFFEADFC8),
  surface: Color(0xFFF6EEDD),
  raised: Color(0xFFE2D4B8),
  nav: Color(0xFFF1E7D3),
  accent: Color(0xFF9A3412),
  onAccent: Color(0xFFFFF8EC),
  accent2: Color(0xFF2F6B3F),
  gold: Color(0xFF8A5A00),
  sky: Color(0xFF275F87),
  rose: Color(0xFFA3263E),
  text: Color(0xFF2A1E14),
  muted: Color(0xFF6B5A48),
  soft: Color(0xFF4A3B2D),
  lineBase: Color(0xFF2A1E14),
  ocean1: Color(0xFFDCCDAA),
  ocean2: Color(0xFFC4AF86),
  rim: Color(0xFF8F7650),
  land: Color(0xFFF4EBD7),
  night: Color(0xFF3B2A17),
  nightOpacity: 0.2,
  stars: false,
  artTint: Color(0xFFEBCDB4),
);

const graphite = SkyPalette(
  id: 'graphite',
  name: 'Graphite',
  blurb: 'Soft neutral dark, easy on the eyes',
  brightness: Brightness.dark,
  bg: Color(0xFF131416),
  surface: Color(0xFF1D1F22),
  raised: Color(0xFF272A2E),
  nav: Color(0xFF17181B),
  accent: Color(0xFF8AB4F8),
  onAccent: Color(0xFF0B1A33),
  accent2: Color(0xFF7DD3A8),
  gold: Color(0xFFF2C14E),
  sky: Color(0xFF67C5E0),
  rose: Color(0xFFF28B82),
  text: Color(0xFFE8EAED),
  muted: Color(0xFF9AA0A6),
  soft: Color(0xFFC4C7CC),
  lineBase: Color(0xFFFFFFFF),
  ocean1: Color(0xFF25282D),
  ocean2: Color(0xFF17191C),
  rim: Color(0xFF3A3E45),
  land: Color(0xFF3D4249),
  night: Color(0xFF060708),
  nightOpacity: 0.4,
  stars: true,
  artTint: Color(0xFF1E2C44),
);

const List<SkyPalette> palettes = [midnight, daylight, onyx, mist, dial, graphite];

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
