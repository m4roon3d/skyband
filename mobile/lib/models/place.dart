/// A point on the map that stations are tuned around.
class Place {
  const Place({
    required this.city,
    required this.lat,
    required this.lng,
    this.region = '',
    this.country = '',
    this.countryCode = '',
  });

  final String city;
  final String region;
  final String country;
  final String countryCode;
  final double lat;
  final double lng;

  String get subtitle => [region, country].where((s) => s.trim().isNotEmpty).join(', ');

  Map<String, dynamic> toJson() =>
      {'city': city, 'region': region, 'country': country, 'countryCode': countryCode, 'lat': lat, 'lng': lng};

  static Place? fromJson(Object? j) {
    if (j is! Map) return null;
    final lat = j['lat'], lng = j['lng'];
    if (lat is! num || lng is! num) return null;
    return Place(
      city: '${j['city'] ?? 'Somewhere'}',
      region: '${j['region'] ?? ''}',
      country: '${j['country'] ?? ''}',
      countryCode: '${j['countryCode'] ?? ''}',
      lat: lat.toDouble(),
      lng: lng.toDouble(),
    );
  }
}

/// How far around the current place to look for stations.
enum Scope { nearby, region, country, world }

extension ScopeLabel on Scope {
  String get label => switch (this) {
        Scope.nearby => 'Nearby',
        Scope.region => 'State',
        Scope.country => 'Country',
        Scope.world => 'World',
      };
}
