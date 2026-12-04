import 'package:material_ui/material_ui.dart';

/// skyband palette, matching the web app.
class Sky {
  static const bg = Color(0xFF070B12);
  static const surface = Color(0xFF0E1521);
  static const raised = Color(0xFF151E2D);
  static const line = Color(0x14FFFFFF);
  static const orange = Color(0xFFFF7A18);
  static const green = Color(0xFF2EE59D);
  static const amber = Color(0xFFFBBF24);
  static const sky = Color(0xFF38BDF8);
  static const rose = Color(0xFFFB7185);
  static const text = Color(0xFFE2E8F0);
  static const muted = Color(0xFF94A3B8);

  static Color signal(int pct) => pct >= 88
      ? green
      : pct >= 72
          ? sky
          : pct >= 52
              ? amber
              : rose;
}

ThemeData skyTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Sky.orange,
    brightness: Brightness.dark,
    primary: Sky.orange,
    secondary: Sky.green,
    surface: Sky.surface,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Sky.bg,
    canvasColor: Sky.bg,
    dividerColor: Sky.line,
    appBarTheme: const AppBarTheme(backgroundColor: Sky.bg, foregroundColor: Sky.text, elevation: 0, centerTitle: false),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Sky.surface,
      indicatorColor: Sky.orange.withValues(alpha: 0.18),
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Sky.raised,
      selectedColor: Sky.orange.withValues(alpha: 0.22),
      side: const BorderSide(color: Sky.line),
      labelStyle: const TextStyle(fontSize: 12, color: Sky.text),
      shape: const StadiumBorder(),
    ),
    snackBarTheme: const SnackBarThemeData(backgroundColor: Sky.raised, contentTextStyle: TextStyle(color: Sky.text), behavior: SnackBarBehavior.floating),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Sky.surface, showDragHandle: true),
  );
}
