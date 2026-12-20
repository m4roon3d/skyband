/// A radio station, normalised from a Radio Browser record (or a built-in catalogue entry).
class Station {
  const Station({
    required this.id,
    required this.name,
    required this.url,
    this.country = '',
    this.countryCode = '',
    this.region = '',
    this.tags = '',
    this.language = '',
    this.codec = '',
    this.bitrate = 0,
    this.homepage = '',
    this.favicon = '',
    this.lat,
    this.lng,
    this.clicks = 0,
    this.votes = 0,
    this.clickTrend = 0,
    this.lastCheckOk = true,
  });

  final String id;
  final String name;
  final String url;
  final String country;
  final String countryCode;
  final String region;
  final String tags;
  final String language;
  final String codec;
  final int bitrate;
  final String homepage;
  final String favicon;
  final double? lat;
  final double? lng;
  final int clicks;
  final int votes;
  final int clickTrend;
  final bool lastCheckOk;

  bool get hasGeo => lat != null && lng != null && !(lat == 0 && lng == 0);
  bool get isHls => RegExp(r'\.m3u8(\?|$)', caseSensitive: false).hasMatch(url) || codec.toUpperCase() == 'HLS';
  bool get isFeatured => id.startsWith('featured-');

  /// A stream you added yourself (pasted link).
  bool get isCustom => id.startsWith('custom-');

  Band get band => detectBand(name, tags);

  /// "Bengaluru, India" style subtitle.
  String get place => [region, country].where((s) => s.trim().isNotEmpty).join(', ');

  /// "AAC · 128k" style label.
  String get quality {
    final c = isHls ? 'HLS' : (codec.isEmpty ? 'STREAM' : codec.toUpperCase());
    return bitrate > 0 ? '$c · ${bitrate}k' : c;
  }

  /// 15–98 estimated playability, mirroring the web app's meter.
  int get reliability {
    var pct = 28;
    pct += lastCheckOk ? 30 : -20;
    // Plain-http streams play fine on Android; https still ranks a little higher.
    pct += url.startsWith('https://') ? 14 : 6;
    final c = codec.toUpperCase();
    if (const ['MP3', 'AAC', 'AAC+', 'OGG'].contains(c)) {
      pct += 12;
    } else if (isHls) {
      pct += 7;
    } else {
      pct += 3;
    }
    if (clicks >= 200) {
      pct += 10;
    } else if (clicks >= 20) {
      pct += 6;
    } else if (clicks > 0) {
      pct += 2;
    }
    if (clickTrend > 0) pct += 4;
    return pct.clamp(15, 98);
  }

  static double? _num(Object? v) {
    if (v == null || v == '') return null;
    if (v is num) return v.toDouble();
    return double.tryParse('$v');
  }

  static int _int(Object? v) => _num(v)?.round() ?? 0;

  factory Station.fromRadioBrowser(Map<String, dynamic> j) {
    final url = '${j['url_resolved'] ?? ''}'.trim().isNotEmpty ? '${j['url_resolved']}'.trim() : '${j['url'] ?? ''}'.trim();
    final lat = _num(j['geo_lat']);
    final lng = _num(j['geo_long']);
    final check = j['lastcheckok'];
    return Station(
      id: '${j['stationuuid'] ?? url}',
      name: '${j['name'] ?? 'Unnamed'}'.trim().isEmpty ? 'Unnamed' : '${j['name']}'.trim(),
      url: url,
      country: '${j['country'] ?? ''}'.trim(),
      countryCode: '${j['countrycode'] ?? ''}'.trim().toUpperCase(),
      region: '${j['state'] ?? ''}'.trim(),
      tags: '${j['tags'] ?? ''}'.trim(),
      language: '${j['language'] ?? ''}'.trim(),
      codec: '${j['codec'] ?? ''}'.trim(),
      bitrate: _int(j['bitrate']),
      homepage: '${j['homepage'] ?? ''}'.trim(),
      favicon: '${j['favicon'] ?? ''}'.trim(),
      lat: lat,
      lng: lng,
      clicks: _int(j['clickcount']),
      votes: _int(j['votes']),
      clickTrend: _int(j['clicktrend']),
      lastCheckOk: check == null || check == 1 || check == true || check == '1',
    );
  }

  Map<String, dynamic> toJson() => {
        'stationuuid': id,
        'name': name,
        'url_resolved': url,
        'country': country,
        'countrycode': countryCode,
        'state': region,
        'tags': tags,
        'language': language,
        'codec': codec,
        'bitrate': bitrate,
        'homepage': homepage,
        'favicon': favicon,
        'geo_lat': lat,
        'geo_long': lng,
        'clickcount': clicks,
        'votes': votes,
        'clicktrend': clickTrend,
        'lastcheckok': lastCheckOk ? 1 : 0,
      };

  factory Station.fromJson(Map<String, dynamic> j) => Station.fromRadioBrowser(j);

  @override
  bool operator ==(Object other) => other is Station && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

enum Band { fm, am, web }

/// Same heuristic as the web app: frequency numbers or FM/AM words in the name or tags.
Band detectBand(String name, String tags) {
  final text = '$name $tags';
  final fm = RegExp(r'\b(8[7-9]|9\d|10[0-8])(\.\d)?\s*(mhz|fm)?\b', caseSensitive: false).firstMatch(text);
  final hasFmWord = RegExp(r'\bfm\b|fm\s*\d|\d\s*fm|rainbow|mirchi|radio\s*city|vividh\s*bharati|bbc\s*radio|classic\s*fm|kiss\s*fm|capital\s*fm',
          caseSensitive: false)
      .hasMatch(text);
  final am = RegExp(r'\b([5-9]\d{2}|1[0-7]\d{2})\s*(khz|am|mw)\b', caseSensitive: false).hasMatch(text) ||
      RegExp(r'\b(am|mw)\s*([5-9]\d{2}|1[0-7]\d{2})\b', caseSensitive: false).hasMatch(text);
  final hasAmWord = RegExp(r'\bam\b|\bmw\b|medium\s*wave|akashvani|all\s*india\s*radio', caseSensitive: false).hasMatch(text);
  if (am) return Band.am;
  if (hasAmWord && !hasFmWord) return Band.am;
  if (fm != null && (fm.group(3) != null || hasFmWord || fm.group(2) != null)) return Band.fm;
  if (hasFmWord) return Band.fm;
  return Band.web;
}

/// All India Radio / Akashvani / Prasar Bharati matcher, identical to the web app's AIR tab.
final RegExp airNameRe = RegExp(
  r'\b(all\s*india\s*radio|a{1,2}kashvani|vividh\s*bharati|news\s*on\s*air|prasar\s*bharati|fm\s*gold|fm\s*rainbow|air\s*fm)\b|^air\b',
  caseSensitive: false,
);

bool isAirStation(Map<String, dynamic> raw) {
  if ('${raw['countrycode'] ?? ''}'.toUpperCase() != 'IN') return false;
  final name = '${raw['name'] ?? ''}';
  final tags = '${raw['tags'] ?? ''}';
  final homepage = '${raw['homepage'] ?? ''}';
  return airNameRe.hasMatch(name) ||
      RegExp(r'\b(akashvani|all india radio|prasar bharati)\b', caseSensitive: false).hasMatch('$tags $homepage') ||
      RegExp(r'(newsonair|prasarbharati)\.', caseSensitive: false).hasMatch(homepage);
}

const List<String> airQueries = [
  'All India Radio',
  'Akashvani',
  'Aakashvani',
  'Vividh Bharati',
  'AIR FM',
  'News On AIR',
  'FM Gold',
  'FM Rainbow',
  'Prasar Bharati',
];
