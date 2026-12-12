import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/station.dart';

/// A song on the air: from the stream's own title, a station's open feed, or recognition.
class Song {
  const Song({
    required this.title,
    this.artist = '',
    this.album = '',
    this.links = const {},
    this.source = SongSource.stream,
    this.query = '',
    this.note = '',
    this.onCatalogue,
  });

  final String title;
  final String artist;
  final String album;

  /// Direct links a recognizer returned (service → URL), used ahead of search links.
  final Map<String, String> links;
  final SongSource source;

  /// Better search text from the AI (proper spelling, no station branding). Empty: built from artist and title.
  final String query;

  /// A line of the lyrics the AI heard, shown with a best guess.
  final String note;

  /// True: found on Apple Music or Deezer. False: looked for and not found anywhere. Null: not checked.
  final bool? onCatalogue;

  Song copyWith({String? title, String? artist, Map<String, String>? links, SongSource? source, String? query, String? note, bool? onCatalogue}) => Song(
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album,
        links: links ?? this.links,
        source: source ?? this.source,
        query: query ?? this.query,
        note: note ?? this.note,
        onCatalogue: onCatalogue ?? this.onCatalogue,
      );

  /// For the saved song list (and backups).
  Map<String, Object?> toJson() => {
        't': title,
        'a': artist,
        'l': links,
        'src': source.name,
        if (query.isNotEmpty) 'q': query,
        if (note.isNotEmpty) 'n': note,
        if (onCatalogue != null) 'c': onCatalogue,
      };

  static Song? fromJson(Map<Object?, Object?> m) => m['t'] is! String
      ? null
      : Song(
          title: m['t'] as String,
          artist: '${m['a'] ?? ''}',
          links: {if (m['l'] is Map) for (final e in (m['l'] as Map).entries) '${e.key}': '${e.value}'},
          source: SongSource.values.firstWhere((v) => v.name == m['src'], orElse: () => SongSource.stream),
          query: m['q'] is String ? m['q'] as String : '',
          note: m['n'] is String ? m['n'] as String : '',
          onCatalogue: m['c'] is bool ? m['c'] as bool : null,
        );

  /// "Artist — Title", or just the title.
  String get display => artist.isEmpty ? title : '$artist — $title';

  /// Parses "Artist - Title" (also –, —, " by "). Without a separator the whole text is the title.
  factory Song.parse(String text, {SongSource source = SongSource.stream}) {
    final t = text.trim();
    for (final sep in const [' - ', ' – ', ' — ', ' | ']) {
      final i = t.indexOf(sep);
      if (i > 0 && i < t.length - sep.length) {
        return Song(artist: t.substring(0, i).trim(), title: t.substring(i + sep.length).trim(), source: source);
      }
    }
    final by = RegExp(r'^(.+?)\s+by\s+(.+)$', caseSensitive: false).firstMatch(t);
    if (by != null) return Song(title: by.group(1)!.trim(), artist: by.group(2)!.trim(), source: source);
    return Song(title: t, source: source);
  }

  @override
  bool operator ==(Object other) => other is Song && other.display.toLowerCase() == display.toLowerCase();

  @override
  int get hashCode => display.toLowerCase().hashCode;
}

/// stream: the station's title text. feed: its official now-playing feed. identified: a recognition
/// service, or an AI guess confirmed on a streaming catalogue. guess: the AI's unconfirmed guess.
enum SongSource { stream, feed, identified, guess }

/// A streaming service the song can be opened in.
class SongLink {
  const SongLink(this.id, this.label, this.url, {this.app});
  final String id;
  final String label;
  final Uri url;

  /// Opens the service's own app straight to its search, tried before [url] (e.g. spotify:search:…).
  final Uri? app;
}

/// Where to listen: direct links from recognition first, then searches that open the app if installed.
/// What to type into a streaming app's search: no "(Radio Edit)", "[Live]", "feat. …" or "Official Video".
String searchText(Song s) {
  if (s.query.trim().isNotEmpty) return s.query.trim();
  String clean(String x) => x
      .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), ' ')
      .replaceAll(RegExp(r'\s(feat\.?|ft\.?|featuring)\s.*$', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\b(official (music )?video|official audio|lyrics?( video)?|radio edit|remaster(ed)?( \d{4})?|hd|hq)\b', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'[\s\-–—|]+$'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final t = clean(s.title).isEmpty ? s.title.trim() : clean(s.title);
  final a = clean(s.artist.split(RegExp(r',|&| x | and ', caseSensitive: false)).first);
  return a.isEmpty ? t : '$a $t';
}

List<SongLink> songLinks(Song s) {
  final q = Uri.encodeComponent(searchText(s));
  Uri direct(String key, String fallback) => Uri.parse(s.links[key] ?? fallback);
  return [
    SongLink('spotify', 'Spotify', direct('spotify', 'https://open.spotify.com/search/$q'),
        app: s.links.containsKey('spotify') ? null : Uri.parse('spotify:search:$q')),
    SongLink('ytmusic', 'YouTube Music', direct('ytmusic', 'https://music.youtube.com/search?q=$q')),
    SongLink('apple', 'Apple Music', direct('apple', 'https://music.apple.com/search?term=$q')),
    SongLink('jiosaavn', 'JioSaavn', Uri.parse('https://www.jiosaavn.com/search/$q')),
    SongLink('youtube', 'YouTube', direct('youtube', 'https://www.youtube.com/results?search_query=$q')),
    if (s.links['deezer'] case final l?) SongLink('deezer', 'Deezer', Uri.parse(l)),
    if (s.links['songlink'] case final l?) SongLink('songlink', 'All services', Uri.parse(l)),
  ];
}

/// Cleans an in-stream (ICY) title. Null for what isn't a song: blanks, the station's own name,
/// ads, links, "Unknown", or a bare dash.
String? cleanStreamTitle(String? raw, Station s) {
  if (raw == null) return null;
  var t = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  t = t.replaceAll(RegExp(r"^['\x22]+|['\x22]+$"), '').trim();
  if (t.length < 3 || t.length > 160) return null;
  final low = t.toLowerCase();
  if (RegExp(r'^[\s\-–—|:.]*$').hasMatch(t)) return null;
  if (RegExp(r'https?://|www\.|\.(com|net|org|fm|in)\b').hasMatch(low)) return null;
  const junk = ['unknown', 'untitled', 'advert', 'commercial', 'jingle', 'station id', 'live stream', 'now playing', 'on air', 'no title', 'n/a'];
  if (junk.any((j) => low == j || low.startsWith('$j ') || low.startsWith('$j -') || low.endsWith(' - $j'))) return null;
  String norm(String x) => x.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
  final name = norm(s.name);
  if (name.isNotEmpty && (norm(t) == name || norm(t).startsWith(name) && norm(t).length - name.length < 4)) return null;
  if (name.length >= 4 && norm(t).contains(name) && norm(t).replaceAll(name, '').length < 4) return null; // "Persian Vibe Radio - Persian Vibe Radio"
  return t;
}

/// Identifies a song from a few seconds of audio. Plug in a service here.
abstract class SongRecognizer {
  String get name;

  /// How much of the stream to record for this service.
  int get sampleSeconds => 10;

  /// Null when the service couldn't place it. Throws [RecognizeException] for service errors.
  Future<Song?> identify(Uint8List audio);
}

class RecognizeException implements Exception {
  const RecognizeException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// audd.io: one HTTPS call with the audio file and an API token.
class AuddRecognizer implements SongRecognizer {
  AuddRecognizer(this.token, {http.Client? client}) : _client = client ?? http.Client();

  final String token;
  final http.Client _client;

  @override
  String get name => 'AudD';

  @override
  int get sampleSeconds => 10;

  @override
  Future<Song?> identify(Uint8List audio) async {
    final req = http.MultipartRequest('POST', Uri.parse('https://api.audd.io/'))
      ..fields['api_token'] = token
      ..fields['return'] = 'apple_music,spotify'
      ..files.add(http.MultipartFile.fromBytes('file', audio, filename: 'sample.bin'));
    final http.Response r;
    try {
      r = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 30)));
    } on TimeoutException {
      throw const RecognizeException('The recognition service took too long');
    } catch (_) {
      throw const RecognizeException('Couldn’t reach the recognition service');
    }
    if (r.statusCode != 200) throw RecognizeException('Recognition service error (${r.statusCode})');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (j is! Map) throw const RecognizeException('Unexpected answer from the recognition service');
    if (j['status'] != 'success') {
      final e = j['error'];
      final msg = e is Map ? '${e['error_message'] ?? 'error'}' : 'error';
      throw RecognizeException('Recognition: $msg');
    }
    final res = j['result'];
    if (res is! Map || res['title'] is! String) return null;
    final links = <String, String>{};
    final sp = res['spotify'];
    if (sp is Map && sp['external_urls'] is Map && sp['external_urls']['spotify'] is String) links['spotify'] = sp['external_urls']['spotify'] as String;
    final am = res['apple_music'];
    if (am is Map && am['url'] is String) links['apple'] = am['url'] as String;
    if (res['song_link'] is String && (res['song_link'] as String).startsWith('https://')) links['songlink'] = res['song_link'] as String;
    return Song(
      title: res['title'] as String,
      artist: '${res['artist'] ?? ''}',
      album: '${res['album'] ?? ''}',
      links: links,
      source: SongSource.identified,
    );
  }
}

/// audiotag.info: free up to 3 hours of audio a month. Upload a clip, then ask for the result until it's ready.
class AudioTagRecognizer implements SongRecognizer {
  AudioTagRecognizer(this.key, {http.Client? client, this.pause = const Duration(seconds: 2)}) : _client = client ?? http.Client();

  final String key;
  final http.Client _client;

  /// Between result checks (zero in tests).
  final Duration pause;

  static final _api = Uri.parse('https://audiotag.info/api');

  @override
  String get name => 'AudioTag';

  @override
  int get sampleSeconds => 15; // AudioTag recommends 15 to 30 s

  Future<Map<Object?, Object?>> _post(http.BaseRequest req) async {
    final http.Response r;
    try {
      r = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 30)));
    } on TimeoutException {
      throw const RecognizeException('The recognition service took too long');
    } catch (_) {
      throw const RecognizeException('Couldn’t reach the recognition service');
    }
    if (r.statusCode != 200) throw RecognizeException('Recognition service error (${r.statusCode})');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (j is! Map) throw const RecognizeException('Unexpected answer from the recognition service');
    if (j['success'] != true) throw RecognizeException('Recognition: ${j['error'] ?? 'error'}');
    return j;
  }

  @override
  Future<Song?> identify(Uint8List audio) async {
    final up = http.MultipartRequest('POST', _api)
      ..fields['apikey'] = key
      ..fields['action'] = 'identify'
      ..files.add(http.MultipartFile.fromBytes('file', audio, filename: 'sample.mp3'));
    final job = await _post(up);
    final token = job['token'];
    if (token is! String || token.isEmpty) throw const RecognizeException('Unexpected answer from the recognition service');
    for (var i = 0; i < 15; i++) {
      await Future<void>.delayed(pause);
      final res = await _post(http.Request('POST', _api)..bodyFields = {'apikey': key, 'action': 'get_result', 'token': token});
      final result = res['result'];
      if (result == 'wait') continue;
      if (result != 'found') return null;
      final data = res['data'];
      if (data is! List) return null;
      // The most confident match first.
      final hits = data.whereType<Map>().toList()..sort((a, b) => ((b['confidence'] as num?) ?? 0).compareTo((a['confidence'] as num?) ?? 0));
      for (final h in hits) {
        final tracks = h['tracks'];
        if (tracks is! List) continue;
        for (final t in tracks.whereType<List>()) {
          if (t.isEmpty || '${t[0]}'.trim().isEmpty) continue;
          return Song(
            title: '${t[0]}'.trim(),
            artist: t.length > 1 ? '${t[1]}'.trim() : '',
            album: t.length > 2 ? '${t[2]}'.trim() : '',
            source: SongSource.identified,
          );
        }
      }
      return null;
    }
    throw const RecognizeException('The recognition service took too long');
  }
}

/// Records a few seconds straight from the station's stream (no microphone): a second connection reads
/// about [seconds] of audio. HLS playlists are followed to their newest segments.
class StreamSampler {
  StreamSampler({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const maxBytes = 1500000;

  Future<Uint8List> sample(Station s, {int seconds = 10}) async {
    final uri = Uri.parse(s.url);
    final kbps = s.bitrate > 0 ? s.bitrate.clamp(32, 512) : 128;
    final want = (kbps * 1000 ~/ 8 * seconds).clamp(40000, maxBytes);
    if (uri.path.toLowerCase().endsWith('.m3u8')) return _hls(uri, want);
    return _read(uri, want, Duration(seconds: seconds + 6));
  }

  Future<Uint8List> _read(Uri uri, int want, Duration limit) async {
    final req = http.Request('GET', uri)..headers['User-Agent'] = 'skyband';
    final res = await _client.send(req).timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) throw RecognizeException('The station refused a sample (${res.statusCode})');
    final type = res.headers['content-type'] ?? '';
    if (type.contains('mpegurl')) {
      final text = await res.stream.bytesToString();
      return _hlsText(uri, text, want);
    }
    final out = BytesBuilder(copy: false);
    final done = Completer<void>();
    late final StreamSubscription<List<int>> sub;
    final timer = Timer(limit, () {
      if (!done.isCompleted) done.complete();
    });
    sub = res.stream.listen(
      (chunk) {
        out.add(chunk);
        if (out.length >= want && !done.isCompleted) done.complete();
      },
      onError: (Object e) {
        if (!done.isCompleted) done.complete();
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
    );
    await done.future;
    timer.cancel();
    unawaited(sub.cancel());
    if (out.length < 16000) throw const RecognizeException('Couldn’t record enough of the stream');
    return out.takeBytes();
  }

  Future<Uint8List> _hls(Uri uri, int want) async {
    final r = await _client.get(uri).timeout(const Duration(seconds: 10));
    return _hlsText(uri, r.body, want);
  }

  Future<Uint8List> _hlsText(Uri base, String text, int want, {int depth = 0}) async {
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final uris = [for (final l in lines) if (!l.startsWith('#')) base.resolve(l)];
    if (uris.isEmpty) throw const RecognizeException('Couldn’t read the stream playlist');
    if (lines.any((l) => l.startsWith('#EXT-X-STREAM-INF')) && depth < 2) {
      final r = await _client.get(uris.first).timeout(const Duration(seconds: 10));
      return _hlsText(uris.first, r.body, want, depth: depth + 1);
    }
    final out = BytesBuilder(copy: false);
    for (final u in uris.reversed.take(4).toList().reversed) {
      final r = await _client.get(u).timeout(const Duration(seconds: 15));
      if (r.statusCode < 400) out.add(r.bodyBytes);
      if (out.length >= want) break;
    }
    if (out.length < 16000) throw const RecognizeException('Couldn’t record enough of the stream');
    return out.takeBytes();
  }
}
