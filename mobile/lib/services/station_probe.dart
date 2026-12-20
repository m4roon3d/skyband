import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// What a pasted stream link turned out to be.
class ProbedStream {
  const ProbedStream({required this.url, this.name = '', this.genre = '', this.homepage = '', this.codec = '', this.bitrate = 0});

  /// The playable audio URL (a playlist link is resolved to the stream inside it).
  final String url;
  final String name;
  final String genre;
  final String homepage;
  final String codec;
  final int bitrate;
}

class ProbeFailure implements Exception {
  const ProbeFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Checks a pasted link: follows .pls/.m3u playlists, then reads the stream's own headers
/// (icy-name, icy-genre, bitrate, content type) without downloading more than a few kilobytes.
class StationProber {
  StationProber({http.Client Function()? client}) : _client = client ?? http.Client.new;
  final http.Client Function() _client;

  static String? normalise(String raw) {
    var t = raw.trim();
    if (t.isEmpty) return null;
    final m = RegExp(r'https?://\S+').firstMatch(t);
    if (m != null) t = m.group(0)!;
    if (!t.contains('://')) t = 'http://$t';
    final u = Uri.tryParse(t);
    if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) return null;
    return u.toString();
  }

  /// First stream URL in a .pls, .m3u or plain-list playlist body.
  static String? streamFromPlaylist(String body) {
    for (final line in const LineSplitter().convert(body)) {
      final l = line.trim();
      final pls = RegExp(r'^File\d+\s*=\s*(\S+)', caseSensitive: false).firstMatch(l);
      if (pls != null) return pls.group(1);
      if (l.startsWith('http://') || l.startsWith('https://')) return l;
    }
    return null;
  }

  static String codecFor(String contentType) {
    final t = contentType.toLowerCase();
    if (t.contains('mpeg') || t.contains('mp3')) return 'MP3';
    if (t.contains('aac')) return 'AAC';
    if (t.contains('ogg') || t.contains('opus')) return 'OGG';
    if (t.contains('flac')) return 'FLAC';
    return '';
  }

  Future<ProbedStream> probe(String raw) async {
    final first = normalise(raw);
    if (first == null) throw const ProbeFailure('That doesn’t look like a web link. Paste the stream URL (it starts with http).');
    var url = first;
    for (var hop = 0; hop < 3; hop++) {
      final c = _client();
      try {
        final req = http.Request('GET', Uri.parse(url))
          ..headers['User-Agent'] = 'skyband-android/1.0'
          ..headers['Icy-MetaData'] = '1';
        final res = await c.send(req).timeout(const Duration(seconds: 12));
        if (res.statusCode >= 400) throw ProbeFailure('The server answered ${res.statusCode}. Check the link and try again.');
        final type = (res.headers['content-type'] ?? '').toLowerCase();
        final isList = type.contains('mpegurl') || type.contains('scpls') || type.contains('x-scpls') ||
            RegExp(r'\.(m3u8?|pls)(\?|$)', caseSensitive: false).hasMatch(url) && !type.startsWith('audio/mpeg');
        if (type.contains('vnd.apple.mpegurl') || type.contains('application/x-mpegurl') && url.toLowerCase().contains('.m3u8')) {
          return ProbedStream(url: url, codec: 'HLS');
        }
        if (isList || type.startsWith('text/')) {
          final body = await res.stream.take(64).fold<List<int>>([], (a, b) => a..addAll(b)).timeout(const Duration(seconds: 8));
          final text = utf8.decode(body.length > 65536 ? body.sublist(0, 65536) : body, allowMalformed: true);
          if (text.contains('#EXT-X-')) return ProbedStream(url: url, codec: 'HLS');
          final next = streamFromPlaylist(text);
          if (next == null) {
            throw ProbeFailure(type.contains('html') ? 'That’s a web page, not a stream. Look for a “listen” or .pls/.m3u link on it.' : 'No stream found in that playlist.');
          }
          url = next;
          continue;
        }
        if (!type.startsWith('audio/') && !type.startsWith('application/ogg') && type != 'application/octet-stream' && type.isNotEmpty) {
          throw ProbeFailure('That link sends “$type”, not audio.');
        }
        final h = res.headers;
        return ProbedStream(
          url: url,
          name: (h['icy-name'] ?? '').trim(),
          genre: (h['icy-genre'] ?? '').trim(),
          homepage: (h['icy-url'] ?? '').trim(),
          codec: codecFor(type),
          bitrate: int.tryParse((h['icy-br'] ?? '').split(',').first.trim()) ?? 0,
        );
      } on ProbeFailure {
        rethrow;
      } on TimeoutException {
        throw const ProbeFailure('The stream didn’t answer within 12 seconds.');
      } catch (e) {
        throw ProbeFailure('Couldn’t reach that stream ($e).');
      } finally {
        c.close();
      }
    }
    throw const ProbeFailure('Too many playlists inside playlists.');
  }
}
