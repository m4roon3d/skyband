import '../models/station.dart';
import 'agent.dart';

/// Your taste profile: what you listen to, put into words, and a weekly "5 to try" from stations you haven't heard.

class TasteInput {
  const TasteInput({this.artists = const [], this.tags = const [], this.countries = const [], this.favourites = const [], this.mostPlayed = const [], this.skippedTags = const []});
  final List<String> artists;
  final List<String> tags;
  final List<String> countries;
  final List<String> favourites;
  final List<String> mostPlayed;
  final List<String> skippedTags;

  bool get isEmpty => artists.isEmpty && tags.isEmpty && favourites.isEmpty && mostPlayed.isEmpty;

  String get prompt => [
        if (mostPlayed.isNotEmpty) 'Most listened stations: ${mostPlayed.join('; ')}',
        if (favourites.isNotEmpty) 'Saved stations: ${favourites.join('; ')}',
        if (artists.isNotEmpty) 'Artists heard most: ${artists.join(', ')}',
        if (tags.isNotEmpty) 'Genres and tags: ${tags.join(', ')}',
        if (countries.isNotEmpty) 'Countries: ${countries.join(', ')}',
        if (skippedTags.isNotEmpty) 'Tends to skip: ${skippedTags.join(', ')}',
      ].join('\n');
}

/// Counts, most first, ignoring empty values.
List<String> topOf(Iterable<String> xs, int n) {
  final c = <String, int>{};
  for (final x in xs) {
    final k = x.trim();
    if (k.isNotEmpty) c[k] = (c[k] ?? 0) + 1;
  }
  final l = c.entries.toList()..sort((a, b) => b.value != a.value ? b.value - a.value : a.key.compareTo(b.key));
  return [for (final e in l.take(n)) e.key];
}

const _plain = {'music', 'radio', 'fm', 'am', 'live', 'online', 'hits', 'variety', 'various', 'entertainment', 'local', 'webradio', 'mp3', 'aac'};

List<String> musicTags(String tags) => [for (final t in tags.toLowerCase().split(',')) if (t.trim().length > 1 && !_plain.contains(t.trim())) t.trim()];

const tasteSystem = 'You describe a world-radio listener\'s taste and find them new stations. Reply with JSON only: '
    '{"summary": "one warm sentence, at most 30 words, starting with \\"You\\"", '
    '"tags": [up to 5 lowercase Radio Browser tags for stations they would love but may not know yet, a little adventurous], '
    '"languages": [up to 2 lowercase language names], "countries": [up to 3 ISO alpha-2 codes, may include places they haven\'t tried]}';

class TasteResult {
  const TasteResult(this.summary, this.plan);
  final String summary;
  final MoodPlan plan;
}

TasteResult? parseTaste(String reply) {
  final j = extractJson(reply);
  if (j == null) return null;
  final plan = MoodPlan.fromJson(j, fallbackLabel: '5 to try');
  final summary = '${j['summary'] ?? ''}'.trim();
  if (plan.isEmpty && summary.isEmpty) return null;
  return TasteResult(summary, plan);
}

/// Five picks, no two from the same country when it can be helped, none you know already.
List<Station> pickFive(List<Station> ranked, Set<String> known) {
  final out = <Station>[];
  final countries = <String>{};
  for (final pass in [true, false]) {
    for (final s in ranked) {
      if (out.length == 5) return out;
      if (known.contains(s.id) || out.contains(s)) continue;
      if (pass && s.countryCode.isNotEmpty && !countries.add(s.countryCode)) continue;
      out.add(s);
    }
  }
  return out;
}
