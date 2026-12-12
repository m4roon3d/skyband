import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'song.dart';

/// A song found on Apple Music: its cover and its page there.
class TrackMatch {
  const TrackMatch({this.cover, this.appleUrl, this.deezerUrl});
  final Uri? cover;
  final String? appleUrl;
  final String? deezerUrl;

  /// The page song.link starts from.
  String? get page => appleUrl ?? deezerUrl;
}

/// Album covers for the song on the air, from Apple's free iTunes Search (no key).
/// A cover is only used when the result's artist and title really match: no cover beats a wrong one.
class AlbumArtClient {
  AlbumArtClient({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final _cache = <String, TrackMatch?>{};

  static String _clean(String x) => x
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), ' ') // (Remastered 2011), [Live]
      .replaceAll(RegExp(r'\b(feat|ft|featuring)\b.*$'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static Set<String> _words(String x) => _clean(x).split(' ').where((w) => w.length >= 2).toSet();

  /// Same song? Titles must match (allowing extra words like "- Radio Edit"); artists must share a name.
  static bool matches(Song s, String artist, String track) {
    final a = _clean(s.title), b = _clean(track);
    if (a.isEmpty || b.isEmpty) return false;
    final titleOk = a == b || (a.length >= 4 && b.startsWith(a)) || (b.length >= 4 && a.startsWith(b));
    if (!titleOk) return false;
    final mine = _words(s.artist), theirs = _words(artist);
    if (mine.isEmpty) return false; // a title alone is too ambiguous
    return mine.intersection(theirs).any((w) => w.length >= 3) || _clean(artist).contains(_clean(s.artist));
  }

  /// A ~600 px cover, or null.
  Future<Uri?> find(Song s) async => (await lookup(s))?.cover;

  /// The matching track on Apple Music (cover and link), or null.
  Future<TrackMatch?> lookup(Song s) async {
    if (s.artist.isEmpty || s.title.isEmpty) return null;
    final key = s.display.toLowerCase();
    if (_cache.containsKey(key)) return _cache[key];
    TrackMatch? found;
    try {
      final q = Uri.https('itunes.apple.com', '/search', {'term': '${s.artist} ${s.title}', 'media': 'music', 'entity': 'song', 'limit': '8'});
      final r = await _client.get(q).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final results = j is Map ? j['results'] : null;
        if (results is List) {
          for (final x in results.whereType<Map>()) {
            final art = x['artworkUrl100'];
            if (art is! String || !art.startsWith('https://')) continue;
            if (!matches(s, '${x['artistName'] ?? ''}', '${x['trackName'] ?? ''}')) continue;
            final page = x['trackViewUrl'];
            found = TrackMatch(
              cover: Uri.parse(art.replaceFirst(RegExp(r'/\d+x\d+(bb)?\.(jpg|png)$'), '/600x600bb.jpg')),
              appleUrl: page is String && page.startsWith('https://') ? page : null,
            );
            break;
          }
        }
      }
    } catch (_) {
      return null; // offline: try again next time
    }
    if (_cache.length > 200) _cache.clear();
    _cache[key] = found;
    return found;
  }
}

/// The same check on Deezer's free search (no key). Deezer carries a lot of music Apple doesn't,
/// e.g. many Iranian, Arabic and Turkish independent releases.
class DeezerClient {
  DeezerClient({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final _cache = <String, TrackMatch?>{};

  Future<TrackMatch?> lookup(Song s) async {
    if (s.artist.isEmpty || s.title.isEmpty) return null;
    final key = s.display.toLowerCase();
    if (_cache.containsKey(key)) return _cache[key];
    TrackMatch? found;
    try {
      final q = Uri.https('api.deezer.com', '/search', {'q': '${s.artist} ${s.title}', 'limit': '8'});
      final r = await _client.get(q).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final data = j is Map ? j['data'] : null;
      if (data is List) {
        for (final x in data.whereType<Map>()) {
          final artist = x['artist'] is Map ? '${(x['artist'] as Map)['name'] ?? ''}' : '';
          if (!AlbumArtClient.matches(s, artist, '${x['title'] ?? ''}')) continue;
          final link = x['link'];
          final album = x['album'];
          final cover = album is Map ? album['cover_xl'] ?? album['cover_big'] : null;
          found = TrackMatch(
            cover: cover is String && cover.startsWith('https://') ? Uri.parse(cover) : null,
            deezerUrl: link is String && link.startsWith('https://') ? link : null,
          );
          break;
        }
      }
    } catch (_) {
      return null; // offline: try again next time
    }
    if (_cache.length > 200) _cache.clear();
    _cache[key] = found;
    return found;
  }
}

/// Exact links to one track on every service, from song.link (Odesli; free, no key), given its Apple Music
/// or Deezer page.
class SongLinkClient {
  SongLinkClient({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final _cache = <String, Map<String, String>>{};

  static const _platforms = {'spotify': 'spotify', 'youtubeMusic': 'ytmusic', 'youtube': 'youtube', 'appleMusic': 'apple', 'deezer': 'deezer'};

  /// skyband link ids (spotify, ytmusic, youtube, apple, songlink) to URLs. Empty when unavailable.
  Future<Map<String, String>> links(String pageUrl) async {
    final hit = _cache[pageUrl];
    if (hit != null) return hit;
    final out = <String, String>{if (pageUrl.contains('music.apple.com')) 'apple': pageUrl else if (pageUrl.contains('deezer.com')) 'deezer': pageUrl};
    try {
      final q = Uri.https('api.song.link', '/v1-alpha.1/links', {'url': pageUrl, 'userCountry': 'IN'});
      final r = await _client.get(q).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is Map) {
          final by = j['linksByPlatform'];
          if (by is Map) {
            _platforms.forEach((platform, id) {
              final e = by[platform];
              if (e is Map && e['url'] is String && (e['url'] as String).startsWith('https://')) out[id] = e['url'] as String;
            });
          }
          if (j['pageUrl'] is String && (j['pageUrl'] as String).startsWith('https://')) out['songlink'] = j['pageUrl'] as String;
        }
      }
    } catch (_) {/* the Apple link and searches still work */}
    if (_cache.length > 200) _cache.clear();
    _cache[pageUrl] = out;
    return out;
  }
}
