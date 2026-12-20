import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/ambient.dart';
import '../services/player.dart';
import 'agent.dart';
import 'ai_panel.dart';
import 'cast_sheet.dart';
import 'common.dart';
import 'for_you.dart';
import 'rewind_bar.dart';
import 'song_panel.dart';
import 'together.dart';

Future<void> showNowPlaying(BuildContext context) => Navigator.of(context).push(PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => const NowPlayingScreen(),
      transitionsBuilder: (_, a, _, child) =>
          SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic)).animate(a), child: child),
    ));

/// Full-screen player: track name, signal, controls, Save / Share / Sleep / Alarm, ambient mixer, auto-skip.
class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final s = app.current;
    if (s == null) return Scaffold(backgroundColor: p.bg, appBar: AppBar(backgroundColor: p.bg));
    final fav = app.isFavorite(s);
    final failed = app.failed.contains(s.id);
    final verified = app.verified.contains(s.id);
    final sleepLeft = app.sleepAt?.difference(app.now());
    final alarm = app.alarmAt;
    return Scaffold(
      backgroundColor: p.bg,
      body: Container(
        decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -1.1), radius: 1.2, colors: [p.artTint, p.bg])),
        child: SafeArea(
          child: Material(
            type: MaterialType.transparency,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Row(children: [
              IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.keyboard_arrow_down, color: p.text, size: 30)),
              Expanded(
                child: Text(app.tourActive ? 'World Tour · ${app.place.city}' : app.moodQueue != null ? 'Mood · ${app.moodQueue}' : 'Now playing',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: p.muted, fontWeight: FontWeight.w600)),
              ),
              IconButton(
                tooltip: 'Show on the map',
                onPressed: () {
                  AppScope.read(context).setTab(0);
                  Navigator.of(context).pop();
                },
                icon: Icon(Icons.place_outlined, color: p.text),
              ),
            ]),
            const SizedBox(height: 8),
            Center(
              child: SwipeStations(
              key: const Key('art-swipe'),
              onNext: () => AppScope.read(context).next(),
              onPrevious: () => AppScope.read(context).previous(),
              child: Container(
                width: 210,
                height: 210,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [p.artTint, p.surface], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(34),
                  border: Border.all(color: p.accent.withValues(alpha: 0.3)),
                  boxShadow: [BoxShadow(color: p.accent.withValues(alpha: 0.12), blurRadius: 50, offset: const Offset(0, 20))],
                ),
                clipBehavior: Clip.antiAlias,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  child: app.albumArt == null
                      ? Icon(app.isPlaying ? Icons.graphic_eq : Icons.radio, key: const ValueKey('icon'), size: 92, color: p.accent)
                      : Image.network(
                          app.albumArt.toString(),
                          key: ValueKey(app.albumArt),
                          width: 210,
                          height: 210,
                          fit: BoxFit.cover,
                          semanticLabel: 'Album cover',
                          errorBuilder: (_, _, _) => Icon(Icons.radio, size: 92, color: p.accent),
                        ),
                ),
              ),
              ),
            ),
            const SizedBox(height: 18),
            Text(s.name, textAlign: TextAlign.center, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: p.text)),
            if (app.nowPlayingText != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(app.nowPlayingText!, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: p.soft)),
              ),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SignalBars(pct: s.reliability, failed: failed, verified: verified),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  [
                    failed ? 'Failed this session' : verified ? 'Verified live' : '${s.reliability}% likely to play',
                    if (s.place.isNotEmpty) s.place,
                    s.quality,
                  ].join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: app.status == PlayerStatus.error ? p.rose : p.muted),
                ),
              ),
            ]),
            if (app.currentFormat case final f?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ActionChip(
                  key: const Key('stream-format'),
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(f.isStereo ? Icons.headphones_rounded : Icons.hearing_rounded, size: 16, color: f.isStereo ? p.accent2 : p.gold),
                  label: Text([f.label, if (f.bitrate > 0) '${f.bitrate}k ${f.codec}' else f.codec].join(' · ')),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text(f.label),
                      content: Text('${f.detail}\n\nRead from the stream itself: ${f.codec}${f.bitrate > 0 ? ', ${f.bitrate} kbps' : ''}${f.sampleRate > 0 ? ', ${(f.sampleRate / 1000).toStringAsFixed(f.sampleRate % 1000 == 0 ? 0 : 1)} kHz' : ''}.'),
                      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 18),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(iconSize: 34, tooltip: 'Previous station', onPressed: () => AppScope.read(context).previous(), icon: Icon(Icons.skip_previous_rounded, color: p.text)),
              const SizedBox(width: 22),
              const PlayPauseButton(size: 74),
              const SizedBox(width: 22),
              IconButton(iconSize: 34, tooltip: 'Next station', onPressed: () => AppScope.read(context).next(), icon: Icon(Icons.skip_next_rounded, color: p.text)),
            ]),
            const RewindBar(),
            const SizedBox(height: 18),
            Row(children: [
              _Tool(icon: fav ? Icons.favorite : Icons.favorite_border, label: fav ? 'Saved' : 'Save', active: fav, onTap: () => AppScope.read(context).toggleFavorite(s)),
              _Tool(
                icon: Icons.group_outlined,
                label: 'Together',
                onTap: () => showListenTogether(context, s),
              ),
              if (app.caster != null)
                _Tool(
                  icon: app.casting ? Icons.cast_connected : Icons.cast,
                  label: app.casting ? 'Casting' : 'Cast',
                  active: app.casting,
                  onTap: () => showCastSheet(context),
                ),
              _Tool(
                icon: Icons.bedtime_outlined,
                label: app.sleepAfterSong ? 'Sleep · song' : sleepLeft == null ? 'Sleep' : 'Sleep · ${sleepLeft.inMinutes + 1}m',
                active: sleepLeft != null || app.sleepAfterSong,
                onTap: () => _pickSleep(context),
              ),
              _Tool(
                icon: Icons.alarm,
                label: alarm == null ? 'Alarm' : TimeOfDay.fromDateTime(alarm).format(context),
                active: alarm != null,
                onTap: () => _pickAlarm(context),
              ),
            ]),
            const SongPanel(),
            const CaptionsPanel(),
            const AiPanel(),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
              decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('Ambient mixer', style: TextStyle(fontWeight: FontWeight.w700, color: p.text))),
                  if (app.ambientOn)
                    TextButton(
                      onPressed: () {
                        for (final l in AmbientLayer.values) {
                          AppScope.read(context).setAmbient(l, 0);
                        }
                      },
                      child: const Text('All off'),
                    ),
                ]),
                for (final l in AmbientLayer.values)
                  Row(children: [
                    Icon(switch (l) { AmbientLayer.rain => Icons.water_drop_outlined, AmbientLayer.vinyl => Icons.album_outlined, AmbientLayer.hum => Icons.graphic_eq },
                        size: 19, color: (app.ambientLevels[l] ?? 0) > 0 ? p.sky : p.muted),
                    const SizedBox(width: 8),
                    SizedBox(width: 96, child: Text(l.label, style: TextStyle(fontSize: 13, color: p.soft))),
                    Expanded(
                      child: Slider(
                        value: app.ambientLevels[l] ?? 0,
                        max: 0.6,
                        semanticFormatterCallback: (v) => '${l.label} ${(v / 0.6 * 100).round()} percent',
                        onChanged: (v) => AppScope.read(context).setAmbient(l, v),
                      ),
                    ),
                  ]),
              ]),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              value: app.autoSkip,
              activeTrackColor: p.accent2,
              title: Text('Auto-skip dead streams', style: TextStyle(fontSize: 14, color: p.text)),
              subtitle: Text('Moves on after 12 seconds of silence', style: TextStyle(fontSize: 12, color: p.muted)),
              onChanged: (v) => AppScope.read(context).setAutoSkip(v),
            ),
            TextButton.icon(
              key: const Key('more-like-this'),
              onPressed: () => showMoreLikeThis(context, s),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('More like this'),
            ),
            if (s.homepage.startsWith('http'))
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(s.homepage), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.public, size: 18),
                label: const Text('Station website'),
              ),
          ]),
          ),
        ),
      ),
    );
  }

  Future<void> _pickSleep(BuildContext context) async {
    final app = AppScope.read(context);
    final choice = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const Key('sleep-after-song'),
            leading: const Icon(Icons.music_note_outlined),
            title: const Text('After this song'),
            subtitle: Text(app.song == null ? 'Needs a station that shows song titles' : app.song!.display, maxLines: 1, overflow: TextOverflow.ellipsis),
            enabled: app.song != null,
            onTap: () => Navigator.pop(c, -1),
          ),
          for (final m in const [15, 30, 60, 90]) ListTile(title: Text('$m minutes'), onTap: () => Navigator.pop(c, m)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('The sound fades out gently over the last 30 seconds.', style: TextStyle(fontSize: 12, color: app.palette.muted)),
          ),
          if (app.sleepAt != null || app.sleepAfterSong) ListTile(title: Text('Turn off', style: TextStyle(color: app.palette.rose)), onTap: () => Navigator.pop(c, 0)),
        ]),
      ),
    );
    if (choice == null) return;
    if (choice == -1) {
      app.setSleepAfterSong();
      return;
    }
    app.setSleepTimer(choice == 0 ? null : Duration(minutes: choice));
  }

  Future<void> _pickAlarm(BuildContext context) async {
    final app = AppScope.read(context);
    if (app.alarmAt != null) {
      final off = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Wake-up alarm'),
          content: Text('Set for ${TimeOfDay.fromDateTime(app.alarmAt!).format(context)}. skyband plays your station then, as long as the app is still running in the background.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Turn off')),
          ],
        ),
      );
      if (off == true) app.cancelAlarm();
      return;
    }
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 7, minute: 0), helpText: 'Wake up to skyband at');
    if (t != null) app.setAlarm(t.hour, t.minute);
  }
}

/// Swipe the cover left for the next station, right for the previous one. The cover follows the finger
/// and springs back.
class SwipeStations extends StatefulWidget {
  const SwipeStations({super.key, required this.child, required this.onNext, required this.onPrevious});
  final Widget child;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  @override
  State<SwipeStations> createState() => _SwipeStationsState();
}

class _SwipeStationsState extends State<SwipeStations> with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))
    ..addListener(() => setState(() => _dx = _from * (1 - Curves.easeOut.transform(_back.value))));
  double _dx = 0, _from = 0;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _end(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (_dx < -70 || v < -700) {
      HapticFeedback.lightImpact();
      widget.onNext();
    } else if (_dx > 70 || v > 700) {
      HapticFeedback.lightImpact();
      widget.onPrevious();
    }
    _from = _dx;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      hint: 'Swipe left for the next station, right for the previous one',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _back.stop(),
        onHorizontalDragUpdate: (d) => setState(() => _dx = (_dx + d.delta.dx).clamp(-140.0, 140.0)),
        onHorizontalDragEnd: _end,
        child: Transform.translate(
          offset: Offset(_dx, 0),
          child: Transform.rotate(
            angle: _dx / 1400,
            child: Opacity(opacity: (1 - _dx.abs() / 400).clamp(0.5, 1.0), child: widget.child),
          ),
        ),
      ),
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({required this.icon, required this.label, required this.onTap, this.active = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.sky;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: active ? p.accent.withValues(alpha: 0.12) : p.surface,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 60,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: active ? p.accent : p.text, size: 21),
                const SizedBox(height: 4),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: active ? p.accent : p.muted)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
