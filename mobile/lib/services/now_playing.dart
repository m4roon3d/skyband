import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/station.dart';

/// Track names for stations whose operators publish an open feed (SomaFM, KEXP), same as the web app.
/// Everything fails quietly: no track name just means the normal subtitle stays.
sealed class NowPlayingSource {
  const NowPlayingSource();
}

class SomaSource extends NowPlayingSource {
  const SomaSource(this.channel);
  final String channel;
}

class KexpSource extends NowPlayingSource {
  const KexpSource();
}

NowPlayingSource? nowPlayingSource(Station? s) {
  final url = s?.url ?? '';
  final m = RegExp(r'^https?://[^/]*somafm\.com/([a-z0-9]+?)(?:-\d+)?(?:-(?:mp3|aac|aacp))?(?:[/?.]|$)', caseSensitive: false).firstMatch(url);
  if (m != null) return SomaSource(m.group(1)!.toLowerCase());
  if (RegExp(r'^https?://[^/]*kexp[^/]*/', caseSensitive: false).hasMatch(url)) return const KexpSource();
  return null;
}

class NowPlayingClient {
  NowPlayingClient({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Future<String> fetch(NowPlayingSource src) async {
    try {
      switch (src) {
        case SomaSource(:final channel):
          final r = await _client.get(Uri.parse('https://api.somafm.com/channels.json')).timeout(const Duration(seconds: 8));
          if (r.statusCode != 200) return '';
          final j = jsonDecode(utf8.decode(r.bodyBytes));
          final list = j is Map ? j['channels'] : null;
          if (list is! List) return '';
          for (final c in list) {
            if (c is Map && c['id'] == channel && c['lastPlaying'] is String) return _clip(c['lastPlaying'] as String);
          }
          return '';
        case KexpSource():
          final r = await _client.get(Uri.parse('https://api.kexp.org/v2/plays/?limit=1')).timeout(const Duration(seconds: 8));
          if (r.statusCode != 200) return '';
          final j = jsonDecode(utf8.decode(r.bodyBytes));
          final results = j is Map ? j['results'] : null;
          if (results is! List || results.isEmpty || results.first is! Map) return '';
          final p = results.first as Map;
          if (p['play_type'] != 'trackplay' || p['song'] == null) return '';
          final artist = p['artist'];
          return _clip(artist is String && artist.isNotEmpty ? '$artist — ${p['song']}' : '${p['song']}');
      }
    } catch (_) {
      return '';
    }
  }

  static String _clip(String s) => s.trim().length > 140 ? s.trim().substring(0, 140) : s.trim();
}
