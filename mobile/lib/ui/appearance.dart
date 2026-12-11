import 'dart:math' as math;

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
        label('Theme'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.05,
            children: [for (final t in palettes) _ThemeCard(theme: t, selected: !app.followSun && app.themeId == t.id)],
          ),
        ),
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

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({required this.theme, required this.selected});

  final SkyPalette theme;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    final t = theme;
    return Semantics(
      selected: selected,
      button: true,
      label: '${t.name} theme',
      child: Material(
        color: p.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: selected ? p.accent : p.line, width: selected ? 2 : 1)),
        child: InkWell(
          key: Key('theme-${t.id}'),
          onTap: () => AppScope.read(context).setTheme(t.id),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Stack(children: [
                Positioned.fill(child: CustomPaint(painter: _MiniGlobe(t))),
                Positioned(
                  left: 10,
                  bottom: 8,
                  child: Row(children: [
                    Container(width: 26, height: 8, decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(4))),
                    const SizedBox(width: 5),
                    Container(width: 14, height: 8, decoration: BoxDecoration(color: t.accent2, borderRadius: BorderRadius.circular(4))),
                  ]),
                ),
                if (selected)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: CircleAvatar(radius: 12, backgroundColor: p.accent, child: Icon(Icons.check, size: 15, color: p.onAccent)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 8, 11, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.name, style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
                Text(t.blurb, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: p.muted, height: 1.25)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A small static globe in the theme's own colours, for the theme cards.
class _MiniGlobe extends CustomPainter {
  _MiniGlobe(this.t);
  final SkyPalette t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = t.bg);
    final r = size.width * 0.62;
    final c = Offset(size.width * 0.55, size.height * 0.95);
    final o = Orthographic(lng0: 78, lat0: 14, radius: r, center: c);
    final sphere = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(colors: [t.ocean1, t.ocean2]).createShader(sphere));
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
    final dot = o.project(77.6, 12.97);
    canvas.drawCircle(dot, math.max(3, r * 0.04), Paint()..color = t.accent);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiniGlobe old) => old.t != t;
}
