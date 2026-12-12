import '../models/station.dart';
import 'agent.dart';
import 'song.dart';

/// AI help for the song on the air:
/// - cleaning up a station's title text so the song can be found on Spotify and the others, and
/// - naming a song from a clip of the stream (Gemini listens), with a line of the lyrics it heard.
/// Either way the answer is only called "Identified" once a streaming catalogue confirms it.

/// What the AI made of a song: its names (and a second spelling, e.g. Farsi script or Latin letters).
class SongGuess {
  const SongGuess({
    this.isSong = true,
    this.artist = '',
    this.title = '',
    this.altArtist = '',
    this.altTitle = '',
    this.language = '',
    this.query = '',
    this.lyric = '',
    this.confidence = '',
  });

  /// False for talk, ads, jingles, news and station IDs.
  final bool isSong;
  final String artist;
  final String title;
  final String altArtist;
  final String altTitle;
  final String language;

  /// The best text to type into Spotify's search.
  final String query;

  /// A short line of the lyrics as heard (audio only).
  final String lyric;

  /// high, medium or low (audio only).
  final String confidence;

  bool get named => title.isNotEmpty;

  /// Spellings to look up on the catalogues, best first, without repeats.
  List<Song> get candidates {
    final out = <Song>[];
    void add(String a, String t) {
      if (a.trim().isEmpty || t.trim().isEmpty) return;
      final s = Song(artist: a.trim(), title: t.trim());
      if (!out.contains(s)) out.add(s);
    }

    add(artist, title);
    add(altArtist.isEmpty ? artist : altArtist, altTitle.isEmpty ? title : altTitle);
    add(artist, altTitle);
    add(altArtist, title);
    return out.take(4).toList();
  }

  /// The song as skyband shows it before a catalogue confirms it.
  Song toSong({SongSource source = SongSource.guess}) => Song(
        title: named ? title : 'Unknown song',
        artist: artist,
        source: source,
        query: query.isNotEmpty ? query : (named ? '' : lyric),
        note: lyric,
      );
}

String _s(Object? v) => v is String ? v.trim() : '';

/// Reads the JSON reply of either prompt below. Null when there's no JSON in it.
SongGuess? parseSongGuess(String reply) {
  final j = extractJson(reply);
  if (j == null) return null;
  final song = j['song'] ?? j['music'];
  return SongGuess(
    isSong: song != false,
    artist: _s(j['artist']),
    title: _s(j['title']),
    altArtist: _s(j['artist_alt']),
    altTitle: _s(j['title_alt']),
    language: _s(j['language']),
    query: _s(j['query']),
    lyric: _s(j['lyric']),
    confidence: _s(j['confidence']).toLowerCase(),
  );
}

String _stationLine(Station? st) {
  if (st == null) return '';
  final bits = [
    if (st.country.isNotEmpty) st.country,
    if (st.language.isNotEmpty) st.language,
    if (st.tags.isNotEmpty) st.tags.split(',').take(5).join(', '),
  ];
  return 'Station: ${st.name}${bits.isEmpty ? '' : ' (${bits.join('; ')})'}.';
}

const titleSystem = 'You turn internet-radio "now playing" text into the song\'s proper name, so it can be found '
    'on Spotify, Apple Music and YouTube Music. Reply with JSON only.';

/// Asks a text model (Claude or Gemini) to clean up a station's title text.
String titlePrompt(Song s, Station? st) => '${_stationLine(st)}\n'
    'Now-playing text: "${s.artist.isEmpty ? s.title : '${s.artist} - ${s.title}'}"\n'
    'Reply with JSON: {"song": true or false (false for ads, jingles, shows, news, station IDs), '
    '"artist": "main artist as streaming services spell it", '
    '"title": "song title as streaming services spell it, without station branding, (Remix)/(Live) only if part of the name", '
    '"artist_alt": "the other common spelling: original script (e.g. Persian/Arabic/Hindi script) if you gave Latin, '
    'or the Latin transliteration if you gave the original script; empty if none", '
    '"title_alt": "same for the title", "language": "language of the song in English", '
    '"query": "the best few words to type into Spotify search to find it"}. '
    'Fix spelling, swapped artist/title and transliteration, but never replace it with a different song: '
    'if you don\'t know the song, keep the station\'s words.';

Future<SongGuess?> fixSongTitle(AiModel m, Song s, Station? st) async =>
    parseSongGuess(await m.ask(titleSystem, titlePrompt(s, st), maxTokens: 300));

/// Asks Gemini to name the song in a clip of the stream.
String identifyPrompt(Station? st, {Song? onAir, List<Song> recent = const []}) {
  final hints = [
    _stationLine(st),
    if (onAir != null) 'The station\'s own title text right now: "${onAir.display}" (may be wrong or stale).',
    if (recent.isNotEmpty) 'Songs heard on this station earlier: ${recent.take(5).map((x) => x.display).join('; ')}.',
  ].where((x) => x.isNotEmpty).join('\n');
  return 'This is about 15 seconds of a live radio stream.\n$hints\n'
      'Name the song playing if you recognize it, and transcribe one short line of the lyrics as sung '
      '(in Latin letters, original language). Reply with JSON only: '
      '{"music": true or false (false if it is mostly talk, ads or silence), "artist": "", "title": "", '
      '"artist_alt": "other spelling or script, or empty", "title_alt": "", "language": "language of the song in English", '
      '"lyric": "one short line as sung, or empty for instrumentals", '
      '"query": "best words to type into Spotify search", "confidence": "high, medium or low"}. '
      'Leave artist and title empty if you don\'t actually recognize the song: never name a famous song just because '
      'the style or language matches.';
}
