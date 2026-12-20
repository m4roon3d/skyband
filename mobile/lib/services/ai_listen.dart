import '../models/station.dart';
import 'agent.dart';

/// AI that listens: "What did I miss?" (a summary of the last minutes, from the rewind memory), song meaning,
/// and the ad/chatter check behind "Skip ads".

// =================================================================== what did I miss?

class CatchUp {
  const CatchUp({required this.points, this.language = '', this.music = '', required this.minutes, required this.station});
  final List<String> points;
  final String language;
  final String music;
  final int minutes;
  final String station;
  bool get isEmpty => points.isEmpty && music.isEmpty;
}

String catchUpPrompt(Station s, int minutes) => 'This is the last $minutes minutes of a live radio broadcast from '
    '"${s.name}"${s.place.isEmpty ? '' : ' (${s.place})'}. A listener just tuned in and asks "what did I miss?". '
    'Summarise what was said in 3 to 6 short points in English (translate if it is in another language), most recent last. '
    'Name people, places and topics. Skip ads unless they are all there is. If there was music, say what kind in one short line. '
    'Reply with JSON only: {"language": "the spoken language in English, or empty", "points": ["..."], "music": "one line or empty"}';

CatchUp? parseCatchUp(String reply, Station s, int minutes) {
  final j = extractJson(reply);
  if (j == null) {
    final t = reply.trim();
    return t.isEmpty ? null : CatchUp(points: [t], minutes: minutes, station: s.name);
  }
  final pts = [
    if (j['points'] is List)
      for (final p in j['points'] as List)
        if (p is String && p.trim().isNotEmpty) p.trim(),
  ].take(8).toList();
  return CatchUp(points: pts, language: '${j['language'] ?? ''}'.trim(), music: '${j['music'] ?? ''}'.trim(), minutes: minutes, station: s.name);
}

// =================================================================== song meaning

class SongLine {
  const SongLine(this.original, this.english);
  final String original;
  final String english;
}

class SongMeaning {
  const SongMeaning({this.title = '', this.artist = '', this.language = '', this.about = '', this.lines = const [], this.artistNote = ''});
  final String title;
  final String artist;
  final String language;
  final String about;
  final List<SongLine> lines;
  final String artistNote;
  String get display => artist.isEmpty ? title : '$artist — $title';
  bool get isEmpty => about.isEmpty && lines.isEmpty;
}

/// Asks for the meaning and a translation of the few lines heard, not the full lyrics.
String songMeaningPrompt(Station s, String? known) => 'This is about 20 seconds of a song playing on the radio station '
    '"${s.name}"${s.place.isEmpty ? '' : ' (${s.place})'}.${known == null ? '' : ' The station says it is "$known".'} '
    'Help a listener who may not speak its language. Reply with JSON only: '
    '{"title": "", "artist": "", "language": "the language sung, in English", '
    '"about": "2 or 3 sentences on what the song is about, its mood and any cultural context", '
    '"lines": [{"original": "a line you hear in this clip", "english": "its English meaning"}], '
    '"artistNote": "one sentence about the artist, or empty"}. '
    'Give at most 4 short lines, only ones actually sung in this clip. If it is instrumental, leave lines empty and describe the music. '
    'If you are unsure of the title or artist, leave them empty rather than guess.';

SongMeaning? parseSongMeaning(String reply) {
  final j = extractJson(reply);
  if (j == null) return null;
  final lines = <SongLine>[
    if (j['lines'] is List)
      for (final l in j['lines'] as List)
        if (l is Map && '${l['original'] ?? ''}'.trim().isNotEmpty) SongLine('${l['original']}'.trim(), '${l['english'] ?? ''}'.trim()),
  ].take(4).toList();
  String str(String k) => '${j[k] ?? ''}'.trim();
  final m = SongMeaning(title: str('title'), artist: str('artist'), language: str('language'), about: str('about'), lines: lines, artistNote: str('artistNote'));
  return m.isEmpty ? null : m;
}

// =================================================================== skip ads

enum BreakKind { music, ad, talk, unknown }

final _adWords = RegExp(
  r"adw_ad\s*=\s*'?true|\b(advert|advertisement|advertising|commercials?|ad ?break|adbreak|sponsored|sponsor message|spot ?block|promo|jingle|station id|ident|werbung|publicit[eé]|anuncio|reklam)\b",
  caseSensitive: false,
);

/// What a stream's raw title says about the moment: a song ("Artist - Title"), an ad marker, or a break
/// (nothing, or just the station's own name). Free: no model needed.
BreakKind breakFromTitle(String? raw, Station s) {
  final t = (raw ?? '').trim();
  if (t.isNotEmpty && _adWords.hasMatch(t)) return BreakKind.ad;
  if (t.isEmpty) return BreakKind.unknown;
  final n = normName(t), sn = normName(s.name);
  if (n.isEmpty || n == sn || (sn.length > 3 && n.contains(sn) && !t.contains(' - '))) return BreakKind.talk;
  return t.contains(' - ') || t.contains(' – ') ? BreakKind.music : BreakKind.unknown;
}

/// Stations where talk is the point, so chatter is never skipped there.
bool isTalkStation(Station s) => RegExp(r'\b(news|talk|speech|sport|sports|spoken|podcast|comedy|religio|government|parliament|community)\b', caseSensitive: false)
    .hasMatch('${s.tags} ${s.name}');

const breakCheckPrompt = 'This is about 12 seconds of a live radio stream. Is it mostly a song or music, an advertisement '
    '(or station promo/jingle), or people talking (a DJ, news, chat)? Reply with JSON only: {"kind": "music" | "ad" | "talk"}';

BreakKind parseBreakCheck(String reply) {
  final k = '${extractJson(reply)?['kind'] ?? reply}'.toLowerCase();
  if (k.contains('ad') && !k.contains('talk')) return BreakKind.ad;
  if (k.contains('talk')) return BreakKind.talk;
  if (k.contains('music')) return BreakKind.music;
  return BreakKind.unknown;
}
