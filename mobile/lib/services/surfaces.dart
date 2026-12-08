import 'dart:async';

import 'player.dart';
import '../state/app_state.dart';
import 'art.dart';
import 'device.dart';
import 'media_session.dart';

/// Mirrors AppState onto the surfaces outside the app: the lock screen / notification (media session)
/// and the home-screen widget. Only real changes are sent; AppState notifies several times a second.
class SurfaceSync {
  SurfaceSync({required this.app, this.session, this.device, this.art});

  final AppState app;
  final SessionSink? session;
  final DeviceBridge? device;
  final ArtMaker? art;

  String? _sessionKey;
  String? _widgetKey;
  String? _artKey;
  String? _artPath;
  Uri? _coverUrl;
  String? _coverPath;
  int _seq = 0;

  void start() {
    app.addListener(_onChange);
    _onChange();
  }

  void stop() => app.removeListener(_onChange);

  /// Line one and two as the lock screen and widget show them: the track when the station publishes one.
  static (String, String) lines(AppState app) {
    final s = app.current;
    if (s == null) return ('skyband', 'Tap play to tune in');
    final np = app.nowPlayingText;
    if (np != null && np.isNotEmpty) return (np, s.name);
    return (s.name, s.place.isEmpty ? 'World radio' : s.place);
  }

  static String widgetStatus(PlayerStatus s) => switch (s) {
        PlayerStatus.playing => 'playing',
        PlayerStatus.loading => 'loading',
        PlayerStatus.paused => 'paused',
        PlayerStatus.idle || PlayerStatus.error => 'idle',
      };

  void _onChange() => unawaited(push());

  Future<void> push() async {
    final seq = ++_seq;
    final s = app.current;
    final p = app.palette;

    // Artwork follows the station and the theme; make it once per change.
    final artKey = s == null ? null : '${p.id}|${s.id}|${s.name}';
    if (artKey != _artKey) {
      _artKey = artKey;
      _artPath = null;
      if (s != null && art != null) {
        final f = await art!.make(s.id, s.name, p);
        if (seq != _seq && _artKey != artKey) return; // a newer change took over
        if (_artKey == artKey) _artPath = f?.path;
      }
    }

    // The album cover, when the song's is known: the lock screen loads it itself, the widget needs a file.
    final cover = app.albumArt;
    if (cover != _coverUrl) {
      _coverUrl = cover;
      _coverPath = null;
      if (cover != null && art != null) {
        final f = await art!.cover(cover);
        if (_coverUrl != cover) return; // the song changed meanwhile; that push covers it
        _coverPath = f?.path;
      }
    }

    final (title, subtitle) = lines(app);
    final fav = s != null && app.isFavorite(s);

    final sink = session;
    if (sink != null) {
      final logo = s != null && s.favicon.startsWith('https://') ? Uri.tryParse(s.favicon) : null;
      final info = s == null
          ? null
          : SessionInfo(
              id: s.id,
              title: title,
              artist: subtitle,
              album: 'skyband',
              status: app.status,
              favorite: fav,
              artUri: cover ?? (_artPath != null ? Uri.file(_artPath!) : logo),
            );
      final k = info?.key ?? 'none';
      if (k != _sessionKey) {
        _sessionKey = k;
        sink.publish(info);
      }
    }

    final d = device;
    if (d != null) {
      // Below 30 % the widget sits on the wallpaper itself: light text reads on most wallpapers.
      final clear = app.widgetOpacity < 30;
      final snap = WidgetSnapshot(
        title: title,
        subtitle: subtitle,
        status: s == null ? 'idle' : widgetStatus(app.status),
        favorite: fav,
        hasStation: s != null,
        opacity: app.widgetOpacity,
        glow: app.widgetGlow,
        artPath: _coverPath ?? _artPath,
        initials: s == null ? '♪' : stationInitials(s.name),
        colors: {
          'bg': p.isDark ? p.bg.toARGB32() : p.surface.toARGB32(),
          'text': clear ? 0xFFFFFFFF : p.text.toARGB32(),
          'muted': clear ? 0xD9FFFFFF : p.muted.toARGB32(),
          'accent': p.accent.toARGB32(),
          'accent2': p.accent2.toARGB32(),
          'onAccent': p.onAccent.toARGB32(),
          'gold': p.gold.toARGB32(),
        },
      );
      if (snap.key != _widgetKey) {
        _widgetKey = snap.key;
        await d.updateWidget(snap);
      }
    }
  }
}
