import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/station.dart';

/// skyband's small AI helpers: mood requests, the weekly digest note, "same station?" checks when
/// repairing a dead saved station, and English captions for talk radio. Every model call is made only
/// when you ask for something (or a saved station breaks); keys live on this phone only.

class AgentException implements Exception {
  const AgentException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A language model behind an API key.
abstract class AiModel {
  String get name;

  /// True when it can listen to audio (needed for talk-radio captions).
  bool get hearsAudio => false;

  Future<String> ask(String system, String prompt, {int maxTokens = 500});

  Future<String> listen(Uint8List audio, String mime, String prompt) =>
      Future.error(const AgentException('Captions need a Gemini key (Claude can’t listen to audio)'));
}

Future<Map<Object?, Object?>> _postJson(http.Client client, Uri uri, Map<String, String> headers, Object body, String service,
    {Duration timeout = const Duration(seconds: 45)}) async {
  final http.Response r;
  try {
    r = await client
        .post(uri, headers: {'content-type': 'application/json', ...headers}, body: jsonEncode(body))
        .timeout(timeout);
  } on TimeoutException {
    throw AgentException('$service took too long');
  } catch (_) {
    throw AgentException('Couldn’t reach $service');
  }
  if (r.statusCode == 401 || r.statusCode == 403) throw AgentException('$service rejected the API key');
  if (r.statusCode == 429) throw AgentException('$service is rate-limiting this key, try again in a minute');
  if (r.statusCode != 200) throw AgentException('$service error (${r.statusCode})');
  final j = jsonDecode(utf8.decode(r.bodyBytes));
  if (j is! Map) throw AgentException('Unexpected answer from $service');
  return j;
}

/// Anthropic's Messages API, with the small, cheap Haiku model.
class ClaudeModel extends AiModel {
  ClaudeModel(this.key, {this.model = defaultModel, http.Client? client}) : _client = client ?? http.Client();

  static const defaultModel = 'claude-haiku-5-5';
  final String key;
  final String model;
  final http.Client _client;

  @override
  String get name => 'Claude';

  @override
  Future<String> ask(String system, String prompt, {int maxTokens = 500}) async {
    final j = await _postJson(
      _client,
      Uri.parse('https://api.anthropic.com/v1/messages'),
      {'x-api-key': key, 'anthropic-version': '2023-06-01'},
      {
        'model': model,
        'max_tokens': maxTokens,
        'system': system,
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
      },
      'Claude',
    );
    final content = j['content'];
    if (content is! List) throw const AgentException('Unexpected answer from Claude');
    return [for (final c in content.whereType<Map>()) if (c['type'] == 'text' && c['text'] is String) c['text'] as String].join().trim();
  }
}

/// Google's Gemini API (Flash). It also hears audio, so it does the talk-radio captions.
class GeminiModel extends AiModel {
  GeminiModel(this.key, {this.model = defaultModel, http.Client? client}) : _client = client ?? http.Client();

  static const defaultModel = 'gemini-flash-latest';
  final String key;
  final String model;
  final http.Client _client;

  @override
  String get name => 'Gemini';

  @override
  bool get hearsAudio => true;

  Uri get _uri => Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent');

  Future<String> _generate(List<Map<String, Object?>> parts, {String? system, int maxTokens = 500, Duration timeout = const Duration(seconds: 45)}) async {
    final j = await _postJson(
      _client,
      _uri,
      {'x-goog-api-key': key},
      {
        if (system != null)
          'systemInstruction': {
            'parts': [
              {'text': system},
            ],
          },
        'contents': [
          {'role': 'user', 'parts': parts},
        ],
        'generationConfig': {'maxOutputTokens': maxTokens, 'temperature': 0.2},
      },
      'Gemini',
      timeout: timeout,
    );
    final cands = j['candidates'];
    if (cands is! List || cands.isEmpty || cands.first is! Map) throw const AgentException('Gemini gave no answer');
    final content = (cands.first as Map)['content'];
    final ps = content is Map ? content['parts'] : null;
    if (ps is! List) throw const AgentException('Gemini gave no answer');
    return [for (final p in ps.whereType<Map>()) if (p['text'] is String && p['thought'] != true) p['text'] as String].join().trim();
  }

  @override
  Future<String> ask(String system, String prompt, {int maxTokens = 500}) =>
      _generate([{'text': prompt}], system: system, maxTokens: max(maxTokens, 1024));

  @override
  Future<String> listen(Uint8List audio, String mime, String prompt) => _generate([
        {
          'inlineData': {'mimeType': mime, 'data': base64Encode(audio)},
        },
        {'text': prompt},
      ], maxTokens: 2048, timeout: Duration(seconds: 45 + audio.length ~/ 100000)); // big clips (a few minutes) take longer to upload
}

/// The first JSON object in a model's reply (models sometimes wrap it in prose or ``` fences).
Map<String, Object?>? extractJson(String text) {
  final a = text.indexOf('{'), b = text.lastIndexOf('}');
  if (a < 0 || b <= a) return null;
  try {
    final j = jsonDecode(text.substring(a, b + 1));
    return j is Map<String, Object?> ? j : null;
  } catch (_) {
    return null;
  }
}

List<String> _strings(Object? v, {int limit = 5}) => [
      if (v is List)
        for (final x in v)
          if (x is String && x.trim().isNotEmpty) x.trim().toLowerCase(),
    ].take(limit).toList();

// =================================================================== 1. ask for a mood

/// What to search for: Radio Browser tags, languages and countries, plus a short label for the queue.
class MoodPlan {
  const MoodPlan({this.tags = const [], this.languages = const [], this.countries = const [], this.label = ''});

  final List<String> tags;
  final List<String> languages;

  /// ISO 3166-1 alpha-2 codes, upper case.
  final List<String> countries;
  final String label;

  bool get isEmpty => tags.isEmpty && languages.isEmpty && countries.isEmpty;

  factory MoodPlan.fromJson(Map<String, Object?> j, {String fallbackLabel = ''}) {
    final cc = [
      for (final c in _strings(j['countries'], limit: 3))
        if (RegExp(r'^[a-z]{2}$').hasMatch(c)) c.toUpperCase(),
    ];
    final label = j['label'] is String && (j['label'] as String).trim().isNotEmpty ? (j['label'] as String).trim() : fallbackLabel;
    return MoodPlan(tags: _strings(j['tags']), languages: _strings(j['languages'], limit: 2), countries: cc, label: label);
  }

  static const system = 'You turn a radio listener\'s request into a search of the Radio Browser station directory. '
      'Reply with JSON only, no prose: {"tags":[...],"languages":[...],"countries":[...],"label":"..."}. '
      'tags: up to 5 lowercase genre or mood tags that Radio Browser stations actually use (e.g. "chillout", "ambient", '
      '"instrumental", "lofi", "jazz", "retro", "oldies", "80s", "bollywood", "classical", "dance", "pop", "news", "talk"). '
      'languages: up to 2 lowercase English language names, only if the request implies one (e.g. "tamil", "persian"). '
      'countries: up to 3 ISO 3166-1 alpha-2 codes, only if the request implies a place or a language mostly spoken there. '
      'label: a 2 to 4 word title for the queue.';

  /// Turns the request into a plan without a model: known words only. Used when no key is set or the model fails.
  factory MoodPlan.guess(String text) {
    final words = text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final tags = <String>[], langs = <String>[], cc = <String>[];
    void add(List<String> to, Iterable<String> xs) {
      for (final x in xs) {
        if (!to.contains(x)) to.add(x);
      }
    }

    // Decades: "80s", "1990s", "70's".
    for (final m in RegExp(r'\b(?:19)?([5-9]0)\s*\x27?s\b').allMatches(text.toLowerCase())) {
      add(tags, ['${m.group(1)}s']);
    }
    for (final w in words) {
      if (_wordTags[w] case final t?) add(tags, t);
      if (_languages[w] case final c?) {
        add(langs, [w == 'farsi' ? 'persian' : w]);
        if (c.isNotEmpty) add(cc, [c]);
      }
      if (_countries[w] case final c?) add(cc, [c]);
    }
    final label = words.take(4).map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
    return MoodPlan(tags: tags.take(5).toList(), languages: langs.take(2).toList(), countries: cc.take(3).toList(), label: label);
  }

  /// Directory searches for the plan (each is one Radio Browser query).
  List<Map<String, String>> queries() {
    final out = <Map<String, String>>[];
    final ts = tags.take(4).toList();
    final ls = languages.take(2).toList();
    final cs = countries.take(3).toList();
    for (final t in ts) {
      if (ls.isNotEmpty) {
        for (final l in ls) {
          out.add({'tag': t, 'language': l, 'limit': '60'});
        }
      } else if (cs.isNotEmpty) {
        for (final c in cs) {
          out.add({'tag': t, 'countrycode': c, 'limit': '60'});
        }
      } else {
        out.add({'tag': t, 'limit': '80'});
      }
    }
    // The language or country on its own, so a request like "Tamil retro" still finds Tamil stations that
    // don't carry the "retro" tag; ranking puts the tagged ones first.
    for (final l in ls) {
      out.add({'language': l, 'limit': '100'});
    }
    if (ls.isEmpty) {
      for (final c in cs) {
        out.add({'countrycode': c, 'limit': '100'});
      }
    }
    return out.take(12).toList();
  }
}

const _wordTags = <String, List<String>>{
  'calm': ['chillout', 'ambient'],
  'chill': ['chillout'],
  'chilled': ['chillout'],
  'relax': ['chillout', 'relax'],
  'relaxing': ['chillout', 'relax'],
  'mellow': ['chillout', 'easy listening'],
  'rainy': ['chillout', 'lofi'],
  'rain': ['chillout', 'lofi'],
  'focus': ['lofi', 'ambient'],
  'study': ['lofi', 'ambient'],
  'work': ['lofi', 'ambient'],
  'sleep': ['sleep', 'ambient'],
  'instrumental': ['instrumental'],
  'upbeat': ['dance', 'pop'],
  'energetic': ['dance', 'electronic'],
  'party': ['dance', 'party'],
  'dance': ['dance'],
  'workout': ['dance', 'electronic'],
  'gym': ['dance', 'electronic'],
  'drive': ['pop', 'rock'],
  'retro': ['retro', 'oldies'],
  'old': ['oldies'],
  'oldies': ['oldies'],
  'classic': ['classics'],
  'classics': ['classics'],
  'evergreen': ['oldies'],
  'jazz': ['jazz'],
  'blues': ['blues'],
  'soul': ['soul'],
  'funk': ['funk'],
  'rock': ['rock'],
  'metal': ['metal'],
  'indie': ['indie'],
  'pop': ['pop'],
  'hiphop': ['hip hop'],
  'rap': ['hip hop'],
  'electronic': ['electronic'],
  'techno': ['techno'],
  'house': ['house'],
  'trance': ['trance'],
  'synth': ['synthpop'],
  'synthwave': ['synthwave'],
  'lofi': ['lofi'],
  'ambient': ['ambient'],
  'classical': ['classical'],
  'carnatic': ['carnatic'],
  'hindustani': ['hindustani'],
  'devotional': ['devotional'],
  'bhajan': ['devotional'],
  'bollywood': ['bollywood'],
  'filmi': ['bollywood'],
  'reggae': ['reggae'],
  'latin': ['latin'],
  'salsa': ['salsa'],
  'country': ['country'],
  'folk': ['folk'],
  'world': ['world'],
  'news': ['news'],
  'talk': ['talk'],
  'sports': ['sports'],
  'cricket': ['sports'],
  'kids': ['kids'],
  'christmas': ['christmas'],
  'romantic': ['love songs', 'romantic'],
  'love': ['love songs'],
};

/// Language word → the country most of its stations are in ('' when it's spread out).
const _languages = <String, String>{
  'tamil': 'IN', 'hindi': 'IN', 'telugu': 'IN', 'kannada': 'IN', 'malayalam': 'IN', 'bengali': 'IN', 'marathi': 'IN',
  'punjabi': 'IN', 'gujarati': 'IN', 'urdu': 'PK', 'persian': 'IR', 'farsi': 'IR', 'arabic': '', 'turkish': 'TR',
  'japanese': 'JP', 'korean': 'KR', 'chinese': 'CN', 'mandarin': 'CN', 'cantonese': 'HK', 'thai': 'TH',
  'vietnamese': 'VN', 'indonesian': 'ID', 'spanish': '', 'portuguese': '', 'french': '', 'german': '', 'italian': 'IT',
  'russian': '', 'greek': 'GR', 'dutch': 'NL', 'swedish': 'SE', 'polish': 'PL', 'english': '', 'swahili': '',
  'sinhala': 'LK', 'nepali': 'NP',
};

const _countries = <String, String>{
  'india': 'IN', 'indian': 'IN', 'iran': 'IR', 'iranian': 'IR', 'japan': 'JP', 'brazil': 'BR', 'brazilian': 'BR',
  'mexico': 'MX', 'mexican': 'MX', 'france': 'FR', 'germany': 'DE', 'italy': 'IT', 'spain': 'ES', 'cuba': 'CU',
  'cuban': 'CU', 'jamaica': 'JM', 'nigeria': 'NG', 'nigerian': 'NG', 'kenya': 'KE', 'egypt': 'EG', 'turkey': 'TR',
  'greece': 'GR', 'uk': 'GB', 'british': 'GB', 'usa': 'US', 'american': 'US', 'canada': 'CA', 'australia': 'AU',
  'korea': 'KR', 'china': 'CN', 'thailand': 'TH', 'indonesia': 'ID', 'argentina': 'AR', 'colombia': 'CO',
  'pakistan': 'PK', 'srilanka': 'LK', 'nepal': 'NP', 'ireland': 'IE', 'irish': 'IE', 'portugal': 'PT',
};

/// Best stations for a plan: tag, language and country matches first; skipped and failed ones left out.
List<Station> rankForMood(MoodPlan plan, List<Station> found, {Set<String> skipped = const {}, Set<String> failed = const {}, int limit = 15}) {
  final seenNames = <String>{};
  final scored = <(Station, double)>[];
  for (final s in found) {
    if (skipped.contains(s.id) || failed.contains(s.id)) continue;
    if (!seenNames.add(normName(s.name))) continue;
    final tags = s.tags.toLowerCase();
    final lang = s.language.toLowerCase();
    var score = 0.0;
    for (final t in plan.tags) {
      if (tags.contains(t)) score += 3;
    }
    if (plan.languages.any((l) => lang.contains(l) || tags.contains(l))) score += 3;
    // A country alone only counts when the request named nothing else ("something from Cuba").
    final onlyPlace = plan.tags.isEmpty && plan.languages.isEmpty;
    if (score <= 0 && !onlyPlace) continue;
    if (plan.countries.contains(s.countryCode.toUpperCase())) score += 1.5;
    if (score <= 0) continue;
    score += s.reliability / 25 + log(1 + s.clicks) / 4;
    scored.add((s, score));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final x in scored.take(limit)) x.$1];
}

// =================================================================== 2. remember what you heard

/// One song heard on the radio, with where it played.
class HeardSong {
  const HeardSong({required this.title, this.artist = '', required this.at, this.station = '', this.country = '', this.tags = ''});

  final String title;
  final String artist;
  final DateTime at;
  final String station;
  final String country;
  final String tags;

  String get display => artist.isEmpty ? title : '$artist — $title';

  Map<String, Object> toJson() => {'t': title, 'a': artist, 'at': at.millisecondsSinceEpoch, 's': station, 'c': country, 'g': tags};

  static HeardSong? fromJson(Object? j) {
    if (j is! Map || j['t'] is! String || j['at'] is! num) return null;
    return HeardSong(
      title: j['t'] as String,
      artist: '${j['a'] ?? ''}',
      at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()),
      station: '${j['s'] ?? ''}',
      country: '${j['c'] ?? ''}',
      tags: '${j['g'] ?? ''}',
    );
  }
}

/// Tags that say nothing about the music.
const _plainTags = {
  'music', 'radio', 'fm', 'am', 'internet radio', 'online', 'live', 'hits', 'top 40', 'top40', 'variety', 'various',
  'entertainment', 'public radio', 'community radio', 'local', 'commercial', 'stereo', 'mp3', 'aac', 'webradio', 'web radio',
};

List<(String, int)> _top(Iterable<String> xs, int n) {
  final counts = <String, int>{};
  for (final x in xs) {
    if (x.trim().isEmpty) continue;
    counts[x] = (counts[x] ?? 0) + 1;
  }
  final l = counts.entries.toList()..sort((a, b) => b.value != a.value ? b.value - a.value : a.key.compareTo(b.key));
  return [for (final e in l.take(n)) (e.key, e.value)];
}

/// A week of listening: how many songs, which artists, genres, stations and countries.
class WeeklyDigest {
  WeeklyDigest(this.songs, this.from, this.to);

  final List<HeardSong> songs;
  final DateTime from;
  final DateTime to;

  bool get isEmpty => songs.isEmpty;

  /// Unique songs, newest first (the playlist).
  List<HeardSong> get tracks {
    final seen = <String>{};
    return [for (final s in songs) if (seen.add(s.display.toLowerCase())) s];
  }

  List<(String, int)> get topArtists => _top(songs.map((s) => s.artist), 5);
  List<(String, int)> get topStations => _top(songs.map((s) => s.station), 3);
  List<(String, int)> get countries => _top(songs.map((s) => s.country), 5);
  List<(String, int)> get topTags => _top(
        songs.expand((s) => s.tags.toLowerCase().split(',').map((t) => t.trim()).where((t) => t.length > 1 && !_plainTags.contains(t)).toSet()),
        4,
      );

  /// "You heard 42 songs, mostly jazz and 80s." Plain counting, no model.
  String get summary {
    final n = tracks.length;
    final tags = topTags.take(2).map((t) => t.$1).toList();
    final head = 'You heard $n ${n == 1 ? 'song' : 'songs'}';
    if (tags.isEmpty) return '$head.';
    return '$head, mostly ${tags.join(' and ')}.';
  }

  /// Plain text, one song per line: pastes into TuneMyMusic or Soundiiz to make a Spotify or YouTube Music playlist.
  String get playlistText => tracks.map((s) => s.display).join('\n');

  /// The prompt for a one-sentence description of the week's music.
  String get prompt => 'Songs heard on the radio this week (artist — title), newest first:\n'
      '${tracks.take(60).map((s) => '${s.display}${s.country.isEmpty ? '' : ' [${s.country}]'}').join('\n')}\n\n'
      'In one friendly sentence of at most 25 words, describe what kind of music this listener heard most '
      '(genres, eras, languages or regions). Start with "You heard ${tracks.length} songs".';

  static const system = 'You write short, warm listening summaries for a world radio app. No lists, no emoji.';

  static WeeklyDigest of(List<HeardSong> log, DateTime now) {
    final from = now.subtract(const Duration(days: 7));
    return WeeklyDigest([for (final s in log) if (s.at.isAfter(from) && !s.at.isAfter(now)) s], from, now);
  }
}

/// Monday-based week key, "2026-W50" style (good enough to say "a new week started").
String weekKey(DateTime d) {
  final monday = DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
  final jan1 = DateTime(monday.year, 1, 1);
  final week = (monday.difference(jan1).inDays ~/ 7) + 1;
  return '${monday.year}-W${week.toString().padLeft(2, '0')}';
}

// =================================================================== 3. fix dead stations

/// Station names compared loosely: lower case, letters and digits only.
String normName(String n) => n.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

const _genericWords = {'radio', 'fm', 'am', 'the', 'live', 'online', 'stream', 'hd', 'hq', 'web', 'station', 'official', 'de', 'la', 'el'};

Set<String> _nameWords(String n) =>
    n.toLowerCase().split(RegExp(r'[^\p{L}\p{N}.]+', unicode: true)).where((w) => w.isNotEmpty && !_genericWords.contains(w)).toSet();

/// Candidate replacements for a dead station: [same] has the same name in the same country (plain code is
/// enough), [maybe] only looks similar (a model decides). Both exclude the dead stream and anything failed.
({List<Station> same, List<Station> maybe}) findReplacements(Station dead, List<Station> found, {Set<String> exclude = const {}}) {
  final same = <Station>[], maybe = <Station>[];
  final name = normName(dead.name);
  final words = _nameWords(dead.name);
  final urls = <String>{dead.url};
  bool countryOk(Station s) => dead.countryCode.isEmpty || s.countryCode.isEmpty || s.countryCode.toUpperCase() == dead.countryCode.toUpperCase();
  for (final s in found) {
    if (s.id == dead.id || exclude.contains(s.id) || !urls.add(s.url) || !countryOk(s)) continue;
    if (normName(s.name) == name) {
      same.add(s);
      continue;
    }
    final w = _nameWords(s.name);
    if (words.isEmpty || w.isEmpty) continue;
    final overlap = words.intersection(w).length / words.union(w).length;
    if (overlap >= 0.5) maybe.add(s);
  }
  int rank(Station a, Station b) {
    if (a.lastCheckOk != b.lastCheckOk) return a.lastCheckOk ? -1 : 1;
    return b.reliability != a.reliability ? b.reliability - a.reliability : b.clicks - a.clicks;
  }

  same.sort(rank);
  maybe.sort(rank);
  return (same: same, maybe: maybe.take(4).toList());
}

String _describe(Station s) => [
      'name: ${s.name}',
      if (s.place.isNotEmpty) 'place: ${s.place}',
      if (s.homepage.isNotEmpty) 'website: ${s.homepage}',
      if (s.tags.isNotEmpty) 'tags: ${s.tags}',
      if (s.language.isNotEmpty) 'language: ${s.language}',
    ].join('; ');

const sameStationSystem = 'You check radio station directory entries. Reply with JSON only: {"match": n} where n is the '
    'number of the candidate that is the same broadcaster and channel as the original, or -1 if none is. '
    'A different channel of the same network (e.g. "BBC Radio 2" vs "BBC Radio 3") is NOT a match.';

String sameStationPrompt(Station dead, List<Station> candidates) => 'Original: ${_describe(dead)}\n\nCandidates:\n'
    '${[for (final (i, c) in candidates.indexed) '$i. ${_describe(c)}'].join('\n')}';

/// The candidate a model picked, or null.
Station? pickMatch(String reply, List<Station> candidates) {
  final j = extractJson(reply);
  final n = j?['match'];
  if (n is! num) return null;
  final i = n.toInt();
  return i >= 0 && i < candidates.length ? candidates[i] : null;
}

// =================================================================== 4. translate talk radio

/// The audio type Gemini needs for a station's raw stream, or null when it can't be sent (HLS segments).
String? audioMime(Station s) {
  if (s.isHls) return null;
  final c = s.codec.toUpperCase();
  if (c.startsWith('AAC')) return 'audio/aac';
  if (c == 'OGG' || c == 'VORBIS' || c == 'OPUS') return 'audio/ogg';
  if (c == 'FLAC') return 'audio/flac';
  if (c == 'MP3') return 'audio/mp3';
  final u = s.url.toLowerCase();
  if (RegExp(r'\.aac(\?|$)|aac').hasMatch(u)) return 'audio/aac';
  if (RegExp(r'\.ogg(\?|$)|\.opus(\?|$)').hasMatch(u)) return 'audio/ogg';
  return 'audio/mp3';
}

/// One caption for a stretch of talk radio.
class Caption {
  const Caption({required this.english, this.language = '', this.music = false});
  final String english;
  final String language;

  /// True when the stretch was music, not speech (nothing to translate).
  final bool music;
}

const captionPrompt = 'This is about 15 seconds of a live radio broadcast. If it is mostly people speaking, transcribe the '
    'speech and translate it into natural English. If it is mostly music or silence, say so. Reply with JSON only: '
    '{"speech": true or false, "language": "the spoken language in English, e.g. Persian", "english": "the English translation"}. '
    'If the speech is already English, give it as is.';

Caption? parseCaption(String reply) {
  final j = extractJson(reply);
  if (j == null) {
    final t = reply.trim();
    return t.isEmpty ? null : Caption(english: t);
  }
  final speech = j['speech'] == true;
  final english = '${j['english'] ?? ''}'.trim();
  if (!speech || english.isEmpty) return const Caption(english: '', music: true);
  return Caption(english: english, language: '${j['language'] ?? ''}'.trim());
}
