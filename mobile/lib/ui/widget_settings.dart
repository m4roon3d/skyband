import 'package:material_ui/material_ui.dart';

import '../services/art.dart';
import '../services/player.dart';
import '../services/surfaces.dart';
import 'common.dart';

/// Appearance › Home screen widget: live preview on a sample wallpaper, background opacity, glow, add.
class WidgetSettings extends StatelessWidget {
  const WidgetSettings({super.key});

  static const presets = [('Clear', 0), ('Glass', 35), ('Frosted', 70), ('Solid', 100)];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const WidgetPreview(key: Key('widget-preview')),
        const SizedBox(height: 14),
        Row(children: [
          Text('Background', style: TextStyle(fontWeight: FontWeight.w600, color: p.text)),
          const Spacer(),
          Text(
            app.widgetOpacity == 0 ? 'Fully clear' : '${app.widgetOpacity}%',
            key: const Key('widget-opacity-label'),
            style: TextStyle(fontWeight: FontWeight.w700, color: p.accent, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ]),
        Slider(
          key: const Key('widget-opacity'),
          value: app.widgetOpacity.toDouble(),
          max: 100,
          divisions: 20,
          label: '${app.widgetOpacity}%',
          semanticFormatterCallback: (v) => '${v.round()} percent background',
          onChanged: (v) => AppScope.read(context).setWidgetOpacity(v.round()),
        ),
        Wrap(spacing: 8, children: [
          for (final (name, v) in presets)
            ChoiceChip(
              key: Key('widget-preset-$v'),
              label: Text(name),
              selected: app.widgetOpacity == v,
              onSelected: (_) => AppScope.read(context).setWidgetOpacity(v),
            ),
        ]),
        const SizedBox(height: 10),
        Material(
          color: p.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.line)),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            key: const Key('widget-glow'),
            value: app.widgetGlow,
            onChanged: (v) => AppScope.read(context).setWidgetGlow(v),
            activeThumbColor: p.onAccent,
            activeTrackColor: p.accent2,
            title: Text('Aurora glow', style: TextStyle(fontWeight: FontWeight.w600, color: p.text)),
            subtitle: Text('A soft wash of your theme’s colours behind the controls', style: TextStyle(fontSize: 12, color: p.muted)),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          key: const Key('widget-add'),
          onPressed: () => _add(context),
          icon: const Icon(Icons.add_to_home_screen),
          label: const Text('Add widget to home screen'),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Changes show on the widget right away. Resize it to one row for a slim player.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: p.muted),
          ),
        ),
      ]),
    );
  }

  static Future<void> _add(BuildContext context) async {
    final app = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await app.device?.requestPinWidget() ?? false;
    messenger.showSnackBar(SnackBar(
      content: Text(ok
          ? 'Confirm on your home screen to place the widget'
          : 'Long-press your home screen, tap Widgets, then find skyband'),
    ));
  }
}

/// A Flutter copy of the native widget over a sample wallpaper, so opacity changes can be judged live.
class WidgetPreview extends StatelessWidget {
  const WidgetPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final a = app.widgetOpacity / 100;
    final clear = app.widgetOpacity < 30;
    final text = clear ? Colors.white : p.text;
    final muted = clear ? Colors.white.withValues(alpha: 0.85) : p.muted;
    final glow = app.widgetGlow ? ((70 + app.widgetOpacity * 1.3).clamp(0, 200) / 255) : 0.0;
    final (title, subtitle) = SurfaceSync.lines(app);
    final s = app.current;
    final playing = app.status == PlayerStatus.playing;
    final cardBg = p.isDark ? p.bg : p.surface;
    const shadow = [Shadow(color: Color(0x40000000), blurRadius: 3)];

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        height: 196,
        child: Stack(fit: StackFit.expand, children: [
          const CustomPaint(painter: _SampleWallpaper()),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Container(
                height: 132,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), color: cardBg.withValues(alpha: a)),
                child: Stack(fit: StackFit.expand, children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.85, -1),
                        radius: 1.25,
                        colors: [p.accent.withValues(alpha: 0.7 * glow), p.accent.withValues(alpha: 0.15 * glow), p.accent.withValues(alpha: 0)],
                        stops: const [0, 0.5, 1],
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(1, 1),
                        radius: 1.0,
                        colors: [p.accent2.withValues(alpha: 0.33 * glow), p.accent2.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            gradient: LinearGradient(colors: [p.accent, p.accent2], begin: Alignment.topLeft, end: Alignment.bottomRight),
                          ),
                          child: Text(
                            s == null ? '♪' : stationInitials(s.name),
                            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              playing ? '● LIVE' : (s == null ? 'skyband' : 'PAUSED'),
                              style: TextStyle(fontSize: 10.5, letterSpacing: 1.2, fontWeight: FontWeight.w800, color: playing ? p.accent2 : muted, shadows: shadow),
                            ),
                            Text(title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: text, shadows: shadow)),
                            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: muted, shadows: shadow)),
                          ]),
                        ),
                        Icon(s != null && app.isFavorite(s) ? Icons.favorite : Icons.favorite_border,
                            color: s != null && app.isFavorite(s) ? p.accent : muted, size: 22),
                        const SizedBox(width: 8),
                      ]),
                      const Spacer(),
                      Row(children: [
                        Text('skyband', style: TextStyle(fontSize: 12, letterSpacing: 1, fontWeight: FontWeight.w600, color: muted, shadows: shadow)),
                        const Spacer(),
                        Icon(Icons.skip_previous_rounded, color: text, size: 26),
                        const SizedBox(width: 14),
                        CircleAvatar(
                          radius: 21,
                          backgroundColor: p.accent,
                          child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: p.onAccent, size: 26),
                        ),
                        const SizedBox(width: 14),
                        Icon(Icons.skip_next_rounded, color: text, size: 26),
                        const SizedBox(width: 6),
                      ]),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// A dusk landscape: shows how the widget sits on a busy, colourful wallpaper.
class _SampleWallpaper extends CustomPainter {
  const _SampleWallpaper();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1E2A78), Color(0xFF7B3FA0), Color(0xFFF08A5D)],
          stops: [0, 0.55, 1],
        ).createShader(r),
    );
    canvas.drawCircle(Offset(size.width * 0.78, size.height * 0.62), size.height * 0.2, Paint()..color = const Color(0xFFFFD27A));
    final far = Path()
      ..moveTo(0, size.height * 0.72)
      ..lineTo(size.width * 0.22, size.height * 0.5)
      ..lineTo(size.width * 0.42, size.height * 0.7)
      ..lineTo(size.width * 0.62, size.height * 0.46)
      ..lineTo(size.width, size.height * 0.74)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(far, Paint()..color = const Color(0xFF3B2361));
    final near = Path()
      ..moveTo(0, size.height * 0.86)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.7, size.width * 0.55, size.height * 0.88)
      ..quadraticBezierTo(size.width * 0.8, size.height * 0.98, size.width, size.height * 0.82)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(near, Paint()..color = const Color(0xFF1A1033));
    final star = Paint()..color = const Color(0xCCFFFFFF);
    for (final (x, y) in const [(0.1, 0.12), (0.3, 0.2), (0.52, 0.08), (0.7, 0.18), (0.9, 0.1), (0.18, 0.3)]) {
      canvas.drawCircle(Offset(size.width * x, size.height * y), 1.4, star);
    }
  }

  @override
  bool shouldRepaint(covariant _SampleWallpaper old) => false;
}
