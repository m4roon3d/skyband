import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/song.dart';
import 'common.dart';

/// Now Playing › the song on the air: where it came from, "What's this song?", and where to listen.
class SongPanel extends StatelessWidget {
  const SongPanel({super.key});

  static IconData iconFor(String id) => switch (id) {
        'spotify' => Icons.graphic_eq_rounded,
        'ytmusic' => Icons.play_circle_fill_rounded,
        'apple' => Icons.music_note_rounded,
        'jiosaavn' => Icons.library_music_rounded,
        'youtube' => Icons.smart_display_rounded,
        'deezer' => Icons.album_rounded,
        _ => Icons.link_rounded,
      };

  static Future<void> open(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);

  /// The service's own app straight to its search when it's installed (Spotify ignores web search links), else the web page.
  static Future<void> openLink(SongLink l) async {
    final app = l.app;
    if (app != null) {
      try {
        if (await launchUrl(app, mode: LaunchMode.externalNonBrowserApplication)) return;
      } catch (_) {/* not installed */}
    }
    await open(l.url);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.palette;
    final song = app.song;
    final canId = app.canIdentify;
    final canShazam = app.canShazam;
    if (song == null && !canId && !canShazam && app.songLog.isEmpty) return const SizedBox.shrink();

    final source = switch (song?.source) {
      SongSource.identified => 'Identified',
      SongSource.guess => 'Best guess (AI)',
      SongSource.feed => 'From the station',
      SongSource.stream => 'From the stream',
      null => '',
    };

    return Container(
      key: const Key('song-panel'),
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.queue_music_rounded, size: 18, color: p.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              song == null ? 'Song' : source.toUpperCase(),
              style: TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w800, color: p.muted),
            ),
          ),
          if (app.songLog.isNotEmpty)
            IconButton(
              key: const Key('song-history'),
              tooltip: 'Recent songs',
              visualDensity: VisualDensity.compact,
              onPressed: () => showSongHistory(context),
              icon: Icon(Icons.history_rounded, color: p.muted, size: 20),
            ),
          if (song != null)
            IconButton(
              key: const Key('song-copy'),
              tooltip: 'Copy',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: song.display));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
              },
              icon: Icon(Icons.copy_rounded, color: p.muted, size: 18),
            ),
        ]),
        if (song != null) ...[
          const SizedBox(height: 4),
          Text(song.title, key: const Key('song-title'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.text)),
          if (song.artist.isNotEmpty) Text(song.artist, style: TextStyle(fontSize: 13, color: p.soft)),
          if (song.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('“${song.note}”', key: const Key('song-lyric'), style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: p.muted)),
            ),
          if (song.onCatalogue == false)
            Padding(
              key: const Key('song-not-found'),
              padding: const EdgeInsets.only(top: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.info_outline_rounded, size: 16, color: p.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Not on Spotify, Apple Music or Deezer. This station may play its own library or AI-made music. Search anyway:',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ),
              ]),
            ),
          const SizedBox(height: 10),
          SizedBox(
            height: 38,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final l in songLinks(song))
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    key: Key('song-link-${l.id}'),
                    avatar: Icon(iconFor(l.id), size: 18, color: p.accent),
                    label: Text(l.label),
                    onPressed: () => openLink(l),
                  ),
                ),
            ]),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              canId || canShazam ? 'This station doesn’t name its songs. Find out what’s playing:' : 'This station doesn’t name its songs.',
              style: TextStyle(fontSize: 13, color: p.muted),
            ),
          ),
        if (canId || canShazam) ...[
          const SizedBox(height: 10),
          if (app.identifying)
            Row(children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.accent)),
              const SizedBox(width: 10),
              Text(app.identifyWithAi ? 'Listening to the stream (AI)…' : 'Listening to the stream…', style: TextStyle(color: p.muted)),
            ])
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (canId)
                OutlinedButton.icon(
                  key: const Key('song-identify'),
                  style: OutlinedButton.styleFrom(foregroundColor: p.text, side: BorderSide(color: p.lineStrong)),
                  onPressed: () => AppScope.read(context).identifySong(),
                  icon: Icon(Icons.manage_search_rounded, color: p.accent),
                  label: Text(song == null ? 'What’s this song?' : 'Identify again'),
                ),
              if (canShazam)
                OutlinedButton.icon(
                  key: const Key('song-shazam'),
                  style: OutlinedButton.styleFrom(foregroundColor: p.text, side: BorderSide(color: p.lineStrong)),
                  onPressed: () => AppScope.read(context).openShazam(),
                  icon: Icon(Icons.graphic_eq_rounded, color: p.sky),
                  label: const Text('Shazam it'),
                ),
            ]),
        ],
      ]),
    );
  }
}

/// Songs heard or identified on skyband, newest first; tap one for its links.
Future<void> showSongHistory(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) {
        final app = AppScope.of(c);
        final p = app.palette;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
                child: Row(children: [
                  Expanded(child: Text('Recent songs', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.text))),
                  TextButton(
                    onPressed: () {
                      AppScope.read(c).clearSongLog();
                      Navigator.pop(c);
                    },
                    child: const Text('Clear'),
                  ),
                ]),
              ),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final s in app.songLog)
                    ExpansionTile(
                      title: Text(s.title, style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
                      subtitle: s.artist.isEmpty ? null : Text(s.artist, style: TextStyle(color: p.muted)),
                      leading: Icon(
                        switch (s.source) {
                          SongSource.identified => Icons.manage_search_rounded,
                          SongSource.guess => Icons.auto_awesome_rounded,
                          _ => Icons.radio_rounded,
                        },
                        color: p.accent,
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      children: [
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final l in songLinks(s))
                            ActionChip(
                              avatar: Icon(SongPanel.iconFor(l.id), size: 18, color: p.accent),
                              label: Text(l.label),
                              onPressed: () => SongPanel.openLink(l),
                            ),
                        ]),
                      ],
                    ),
                ]),
              ),
            ]),
          ),
        );
      },
    );
