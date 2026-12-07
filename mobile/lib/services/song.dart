import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/station.dart';

/// A song on the air: from the stream's own title, a station's open feed, or recognition.
class Song {
  const Song({required this.title, this.artist = '', this.album = '', this.links = const {}, this.source = SongSource.stream});

  final String title;
  final String artist;
  final String album;

  /// Direct links a recognizer returned (service → URL), used ahead of search links.
  final Map<String, String> links;
  final SongSource source;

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

enum SongSource { stream, feed, identified }

/// A streaming service the song can be opened in.
class SongLink {
  const SongLink(this.id, this.label, this.url);
  final String id;
  final String label;
  final Uri url;
}

/// Where to listen: direct links from recognition first, then searches that open the app if installed.
List<SongLink> songLinks(Song s) {
  final q = Uri.encodeComponent(s.artist.isEmpty ? s.title : '${s.artist} ${s.title}');
  Uri direct(String key, String fallback) => Uri.parse(s.links[key] ?? fallback);
  return [
    SongLink('spotify', 'Spotify', direct('spotify', 'https://open.spotify.com/search/$q')),
    SongLink('ytmusic', 'YouTube Music', direct('ytmusic', 'https://music.youtube.com/search?q=$q')),
    SongLink('apple', 'Apple Music', direct('apple', 'https://music.apple.com/search?term=$q')),
    SongLink('jiosaavn', 'JioSaavn', Uri.parse('https://www.jiosaavn.com/search/$q')),
    SongLink('youtube', 'YouTube', Uri.parse('https://www.youtube.com/results?search_query=$q')),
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
  return t;
}

/// Identifies a song from a few seconds of audio. Plug in a service here.
abstract class SongRecognizer {
  String get name;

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
