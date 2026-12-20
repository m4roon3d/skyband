import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../geo/projection.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'globe.dart';
import 'theme.dart';
import 'agent.dart';
import 'backup.dart';
import 'lock_screen_status.dart';
import 'recognition_settings.dart';
import 'widget_settings.dart';

/// Settings › Appearance: theme, follow day and night, app font, default map view, day/night shading,
/// the home-screen widget, and the way to encrypted backups.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    Widget label(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Text(t.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.muted)),
        );
    Widget switchRow(String title, String sub, bool value, ValueChanged<bool> onChanged, {Key? key}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: p.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.line)),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              key: key,
              value: value,
              onChanged: onChanged,
              activeThumbColor: p.onAccent,
              activeTrackColor: p.accent2,
              title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: p.text)),
              subtitle: Text(sub, style: TextStyle(fontSize: 12, color: p.muted)),
            ),
          ),
        );
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text('Settings', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)), backgroundColor: p.bg, foregroundColor: p.text),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        label('Theme · ${palettes.length} looks, swipe for more'),
        const ThemeGallery(),
        const SizedBox(height: 10),
        switchRow('Follow day and night', 'Daylight from 6 AM to 6 PM on your phone’s clock, Midnight after', app.followSun,
            (v) => AppScope.read(context).setFollowSun(v),
            key: const Key('follow-sun')),
        label('App font'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (final f in fontChoices)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Material(
                    color: p.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: app.fontId == f.id ? p.accent : p.line, width: app.fontId == f.id ? 2 : 1),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => AppScope.read(context).setFont(f.id),
                      child: SizedBox(
                        height: 60,
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text('Aa', style: TextStyle(fontFamily: f.family, fontSize: 19, fontWeight: FontWeight.w600, color: p.text)),
                          Text(f.label, style: TextStyle(fontSize: 10.5, color: p.muted)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        label('Map opens in'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<MapView>(
            showSelectedIcon: false,
            segments: [for (final v in MapView.values) ButtonSegment(value: v, label: Text(v.label))],
            selected: {app.defaultMapView},
            onSelectionChanged: (s) => AppScope.read(context).setDefaultMapView(s.first),
          ),
        ),
        const SizedBox(height: 10),
        switchRow('Day and night shading', 'Shows where the sun has set on the globe', app.shading, (v) => AppScope.read(context).setShading(v)),
        label('Playback'),
        switchRow('Rewind live radio', 'Keeps the last 15 minutes of MP3 and AAC stations in memory, so you can go back or pause and carry on',
            app.rewindOn, (v) => AppScope.read(context).setRewindOn(v),
            key: const Key('rewind-setting')),
        label('Lock screen'),
        const LockScreenStatus(),
        label('Song recognition'),
        const RecognitionSettings(),
        label('AI agent'),
        const AgentSettings(),
        label('Home screen widget'),
        const WidgetSettings(),
        label('Your data'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: p.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.line)),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: const Key('open-backup'),
              leading: Icon(Icons.enhanced_encryption_outlined, color: p.accent),
              title: Text('Encrypted backup', style: TextStyle(fontWeight: FontWeight.w600, color: p.text)),
              subtitle: Text('Save or restore settings and saved stations', style: TextStyle(fontSize: 12, color: p.muted)),
              trailing: Icon(Icons.chevron_right, color: p.muted),
              onTap: () => openBackup(context),
            ),
          ),
        ),
      ]),
    );
  }
}

/// The theme picker: one sideways-scrolling row of live previews, each card drawn in its own theme's colours.
class ThemeGallery extends StatefulWidget {
  const ThemeGallery({super.key});

  static const double cardWidth = 150;
  static const double gap = 12;

  @override
  State<ThemeGallery> createState() => _ThemeGalleryState();
}

class _ThemeGalleryState extends State<ThemeGallery> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Open with the current theme in view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final app = AppScope.read(context);
      final i = palettes.indexWhere((t) => t.id == app.palette.id);
      if (i <= 0) return;
      final target = i * (ThemeGallery.cardWidth + ThemeGallery.gap) - 40;
      _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return SizedBox(
      height: 236,
      child: ListView.separated(
        key: const Key('theme-gallery'),
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
        clipBehavior: Clip.none,
        itemCount: palettes.length,
        separatorBuilder: (_, __) => const SizedBox(width: ThemeGallery.gap),
        itemBuilder: (_, i) {
          final t = palettes[i];
          return _ThemeCard(theme: t, selected: !app.followSun && app.themeId == t.id, live: app.followSun && app.palette.id == t.id);
        },
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({required this.theme, required this.selected, required this.live});

  final SkyPalette theme;
  final bool selected;

  /// Shown right now by Follow day and night.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    final t = theme;
    final ring = selected ? t.accent : (live ? t.accent.withValues(alpha: 0.6) : p.line);
    return Semantics(
      selected: selected,
      button: true,
      label: '${t.name} theme, ${t.isDark ? 'dark' : 'light'}. ${t.blurb}',
      child: AnimatedScale(
        scale: selected ? 1 : 0.95,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: ThemeGallery.cardWidth,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: ring, width: selected ? 2.5 : 1),
            boxShadow: [
              if (selected) BoxShadow(color: t.accent.withValues(alpha: p.isDark ? 0.45 : 0.35), blurRadius: 22, spreadRadius: 1, offset: const Offset(0, 6)),
              if (!selected) BoxShadow(color: Colors.black.withValues(alpha: p.isDark ? 0.35 : 0.08), blurRadius: 12, offset: const Offset(0, 4)),
            ],
          ),
          child: Material(
            color: t.surface,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(selected ? 21.5 : 23),
            child: InkWell(
              key: Key('theme-${t.id}'),
              splashColor: t.accent.withValues(alpha: 0.2),
              onTap: () {
                HapticFeedback.selectionClick();
                AppScope.read(context).setTheme(t.id);
              },
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  child: Stack(children: [
                    Positioned.fill(child: CustomPaint(painter: _MiniScene(t))),
                    Positioned(left: 9, top: 9, child: _Badge(t, live: live)),
                    if (selected)
                      Positioned(
                        right: 9,
                        top: 9,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle, border: Border.all(color: t.surface, width: 2)),
                          child: Icon(Icons.check, size: 14, color: t.onAccent),
                        ),
                      ),
                    // A tiny World Tour pill, so the accent is seen the way the app uses it.
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(3, 3, 9, 3),
                        decoration: BoxDecoration(
                          color: t.accent,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [BoxShadow(color: t.accent.withValues(alpha: 0.4), blurRadius: 8)],
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(color: t.onAccent, shape: BoxShape.circle),
                            child: Icon(Icons.play_arrow_rounded, size: 12, color: t.accent),
                          ),
                          const SizedBox(width: 5),
                          Text('Tour', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: t.onAccent)),
                        ]),
                      ),
                    ),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: t.lineStrong))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: t.text)),
                      ),
                      for (final c in [t.accent, t.accent2, t.gold, t.sky])
                        Container(
                          width: 9,
                          height: 9,
                          margin: const EdgeInsets.only(left: 3),
                          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: t.line)),
                        ),
                    ]),
                    const SizedBox(height: 2),
                    Text(t.blurb, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: t.muted, height: 1.25)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.t, {required this.live});
  final SkyPalette t;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final fg = t.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: t.surface.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(10), border: Border.all(color: t.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(t.isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded, size: 11, color: t.gold),
        const SizedBox(width: 4),
        Text(live ? 'Now' : (t.isDark ? 'Dark' : 'Light'), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: fg)),
      ]),
    );
  }
}

/// A small evening globe in the theme's own colours: stars, ocean, land, the night edge and home.
class _MiniScene extends CustomPainter {
  _MiniScene(this.t);
  final SkyPalette t;

  static final List<Offset> _stars = () {
    final r = math.Random(11);
    return [for (var i = 0; i < 26; i++) Offset(r.nextDouble(), r.nextDouble() * 0.55)];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = t.bg);
    if (t.stars) {
      final sp = Paint()..color = t.text.withValues(alpha: 0.45);
      for (var i = 0; i < _stars.length; i++) {
        canvas.drawCircle(Offset(_stars[i].dx * size.width, _stars[i].dy * size.height), i % 4 == 0 ? 0.9 : 0.5, sp);
      }
    }
    final r = size.width * 0.62;
    final c = Offset(size.width * 0.62, size.height * 0.84);
    final sphere = Rect.fromCircle(center: c, radius: r);
    // Soft accent halo behind the globe.
    canvas.drawCircle(c, r + 10, Paint()..color = t.accent.withValues(alpha: t.isDark ? 0.10 : 0.07)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    final o = Orthographic(lng0: 74, lat0: 14, radius: r, center: c);
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.4), colors: [t.ocean1, t.ocean2]).createShader(sphere));
    canvas.save();
    canvas.clipPath(Path()..addOval(sphere));
    final land = Path();
    for (final ring in LandData.rings) {
      var vis = false;
      for (var i = 0; i < ring.length; i += 2) {
        if (o.visible(ring[i], ring[i + 1])) {
          vis = true;
          break;
        }
      }
      if (!vis) continue;
      for (var i = 0; i < ring.length; i += 2) {
        final pt = o.project(ring[i], ring[i + 1]);
        i == 0 ? land.moveTo(pt.dx, pt.dy) : land.lineTo(pt.dx, pt.dy);
      }
      land.close();
    }
    canvas.drawPath(land, Paint()..color = t.land);
    canvas.drawPath(land, Paint()
      ..color = t.rim.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5);
    // Early evening in India: the night edge crossing Asia.
    final night = o.nightPath(-23, -3);
    if (night != null) canvas.drawPath(night, Paint()..color = t.night.withValues(alpha: t.nightOpacity));
    final home = o.project(77.6, 12.97);
    canvas.drawCircle(home, 9, Paint()..color = t.accent.withValues(alpha: 0.25));
    canvas.drawCircle(home, 4, Paint()..color = t.accent);
    canvas.restore();
    canvas.drawCircle(c, r, Paint()
      ..color = t.rim
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(covariant _MiniScene old) => old.t != t;
}
