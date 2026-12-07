import 'dart:math';

import '../models/station.dart';

/// "For you": what you listen to, boiled down to genres, languages and countries,
/// then used to find and rank stations you haven't tried yet.

/// Tags too generic to say anything about taste.
const _genericTags = {
  'radio', 'fm', 'am', 'music', 'online', 'internet', 'stream', 'streaming', 'live', 'webradio', 'web radio',
  'station', 'local', 'community', 'public', 'free', 'variety', 'various', 'misc', 'other', 'mp3', 'aac', 'hd',
  'internet radio', 'online radio', 'radio station', 'non-commercial', 'commercial',
};

/// Tag spellings that mean the same thing.
const _tagAliases = {
  'hiphop': 'hip hop', 'hip-hop': 'hip hop', 'rnb': 'r&b', 'rhythm and blues': 'r&b', 'lofi': 'lo-fi', 'lo fi': 'lo-fi',
  'electronica': 'electronic', 'edm': 'electronic', 'classic rock': 'classic rock', 'carnatic music': 'carnatic',
  'bollywood music': 'bollywood', 'hindi songs': 'hindi', 'filmi': 'bollywood', 'film music': 'bollywood',
  'easy listening': 'easy listening', 'chill out': 'chillout', 'chill-out': 'chillout', 'chill': 'chillout',
};

List<String> tagsOf(Station s) => {
      for (final raw in s.tags.toLowerCase().split(RegExp(r'[,;/]')))
        if (raw.trim() case final t when t.length >= 2 && t.length <= 30 && !_genericTags.contains(t)) _tagAliases[t] ?? t,
    }.toList();

String _lang(Station s) => s.language.toLowerCase().split(',').first.trim();

/// What you like, with weights: saved stations count most, then listening time, then the log.
class TasteProfile {
  TasteProfile(this.tags, this.languages, this.countries, this.seeds);

  final Map<String, double> tags;
  final Map<String, double> languages;
  final Map<String, double> countries;

  /// Stations it was built from, with their weight (to explain suggestions).
  final Map<Station, double> seeds;

  bool get isEmpty => seeds.isEmpty;

  static List<String> top(Map<String, double> m, int n) =>
      (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(n).map((e) => e.key).toList();

  factory TasteProfile.from({
    required List<Station> favorites,
    required List<Station> recent,
    Map<String, int> secondsById = const {},
  }) {
    final seeds = <Station, double>{};
    void add(Station s, double w) => seeds[s] = (seeds[s] ?? 0) + w;
    for (final s in favorites) {
      add(s, 5);
    }
    for (var i = 0; i < recent.length && i < 40; i++) {
      add(recent[i], 1.5 * pow(0.93, i).toDouble()); // newer listens count more
    }
    for (final s in seeds.keys.toList()) {
      final secs = secondsById[s.id] ?? 0;
      if (secs > 0) add(s, min(secs / 900, 8)); // up to 8 for two hours or more
    }
    final tags = <String, double>{}, langs = <String, double>{}, countries = <String, double>{};
    seeds.forEach((s, w) {
      final t = tagsOf(s);
      for (final tag in t) {
        tags[tag] = (tags[tag] ?? 0) + w / sqrt(t.length); // a station with 12 tags doesn't shout 12 times
      }
      final l = _lang(s);
      if (l.isNotEmpty) langs[l] = (langs[l] ?? 0) + w;
      if (s.countryCode.isNotEmpty) countries[s.countryCode] = (countries[s.countryCode] ?? 0) + w;
    });
    return TasteProfile(tags, langs, countries, seeds);
  }

  /// Directory searches that should turn up good candidates.
  List<Map<String, String>> queries() {
    final t = top(tags, 4), l = top(languages, 2);
    return [
      for (final tag in t) {'tag': tag, 'limit': '60'},
      if (t.isNotEmpty && l.isNotEmpty) {'tag': t.first, 'language': l.first, 'limit': '60'},
      for (final lang in l) {'language': lang, 'limit': '50'},
    ];
  }
}

/// A suggested station and why.
class Suggestion {
  const Suggestion(this.station, this.score, this.reason);
  final Station station;
  final double score;
  final String reason;
}

String _norm(String x) => x.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

/// Ranks [candidates] against [profile]: shared genres matter most, then language, then country,
/// with a nudge for popular, reliable stations. Leaves out what you already know, near-duplicates,
/// and keeps the list varied (at most [perCountry] from one country).
List<Suggestion> rankSuggestions(
  TasteProfile profile,
  Iterable<Station> candidates, {
  Set<String> knownIds = const {},
  Set<String> failedIds = const {},
  int limit = 24,
  int perCountry = 4,
}) {
  if (profile.isEmpty) return const [];
  final tagTotal = profile.tags.values.fold<double>(0, (a, b) => a + b);
  final langTotal = profile.languages.values.fold<double>(0, (a, b) => a + b);
  final countryTotal = profile.countries.values.fold<double>(0, (a, b) => a + b);
  final knownNames = {for (final s in profile.seeds.keys) _norm(s.name)};
  final knownUrls = {for (final s in profile.seeds.keys) s.url};

  final scored = <Suggestion>[];
  final seen = <String>{};
  for (final c in candidates) {
    if (knownIds.contains(c.id) || failedIds.contains(c.id) || knownUrls.contains(c.url)) continue;
    final n = _norm(c.name);
    if (n.isEmpty || knownNames.contains(n) || !seen.add(n)) continue;
    if (!c.lastCheckOk) continue;

    final tags = tagsOf(c);
    var tagScore = 0.0;
    String? bestTag;
    var bestTagW = 0.0;
    for (final t in tags) {
      final w = profile.tags[t] ?? 0;
      tagScore += w;
      if (w > bestTagW) {
        bestTagW = w;
        bestTag = t;
      }
    }
    final tagPart = tagTotal == 0 ? 0.0 : min(tagScore / tagTotal, 1.0) / sqrt(max(1, tags.length) / 3).clamp(1.0, 3.0);
    final l = _lang(c);
    final langPart = langTotal == 0 || l.isEmpty ? 0.0 : (profile.languages[l] ?? 0) / langTotal;
    final countryPart = countryTotal == 0 ? 0.0 : (profile.countries[c.countryCode] ?? 0) / countryTotal;
    if (tagPart == 0 && langPart == 0) continue; // nothing in common
    final pop = log(c.clicks + 1) / log(5000) * 0.08 + min(c.votes, 2000) / 2000 * 0.04;
    final score = tagPart * 1.6 + langPart * 0.35 + countryPart * 0.15 + pop;
    scored.add(Suggestion(c, score, _reason(profile, bestTag, l, langPart, tagPart)));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));

  final out = <Suggestion>[];
  final perC = <String, int>{};
  for (final s in scored) {
    final cc = s.station.countryCode;
    if ((perC[cc] ?? 0) >= perCountry) continue;
    perC[cc] = (perC[cc] ?? 0) + 1;
    out.add(s);
    if (out.length >= limit) break;
  }
  return out;
}

String _reason(TasteProfile p, String? tag, String lang, double langPart, double tagPart) {
  if (tag != null && tagPart > 0) {
    // The station you like most that has this genre.
    Station? seed;
    var w = 0.0;
    p.seeds.forEach((s, sw) {
      if (sw > w && tagsOf(s).contains(tag)) {
        seed = s;
        w = sw;
      }
    });
    final label = tag.length <= 3 ? tag.toUpperCase() : tag[0].toUpperCase() + tag.substring(1);
    return seed == null ? 'Because you like $label' : '$label, like ${seed!.name}';
  }
  if (langPart > 0 && lang.isNotEmpty) return 'More in ${lang[0].toUpperCase()}${lang.substring(1)}';
  return 'Similar to what you play';
}
