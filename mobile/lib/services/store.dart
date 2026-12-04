import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/place.dart';
import '../models/station.dart';

/// Small key/value persistence: saved stations, listening log, last place/station, settings.
class Store {
  Store(this._prefs);

  final SharedPreferences _prefs;

  static Future<Store> open() async => Store(await SharedPreferences.getInstance());

  static const _fav = 'skyband_favorites';
  static const _recent = 'skyband_recent';
  static const _lastStation = 'skyband_last_station';
  static const _lastPlace = 'skyband_last_place';
  static const _lastScope = 'skyband_last_scope';
  static const _autoSkip = 'skyband_auto_skip';

  List<Station> _list(String key) {
    try {
      final raw = jsonDecode(_prefs.getString(key) ?? '[]');
      if (raw is! List) return [];
      return raw.whereType<Map<String, dynamic>>().map(Station.fromJson).where((s) => s.url.isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _putList(String key, List<Station> list) => _prefs.setString(key, jsonEncode(list.map((s) => s.toJson()).toList()));

  List<Station> get favorites => _list(_fav);
  Future<void> setFavorites(List<Station> list) => _putList(_fav, list);

  List<Station> get recent => _list(_recent);
  Future<void> setRecent(List<Station> list) => _putList(_recent, list.take(50).toList());

  Station? get lastStation {
    try {
      final raw = jsonDecode(_prefs.getString(_lastStation) ?? 'null');
      return raw is Map<String, dynamic> ? Station.fromJson(raw) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setLastStation(Station? s) =>
      s == null ? _prefs.remove(_lastStation) : _prefs.setString(_lastStation, jsonEncode(s.toJson()));

  Place? get lastPlace {
    try {
      return Place.fromJson(jsonDecode(_prefs.getString(_lastPlace) ?? 'null'));
    } catch (_) {
      return null;
    }
  }

  Future<void> setLastPlace(Place p) => _prefs.setString(_lastPlace, jsonEncode(p.toJson()));

  Scope get lastScope {
    final name = _prefs.getString(_lastScope);
    return Scope.values.firstWhere((s) => s.name == name, orElse: () => Scope.nearby);
  }

  Future<void> setLastScope(Scope s) => _prefs.setString(_lastScope, s.name);

  bool get autoSkip => _prefs.getBool(_autoSkip) ?? true;
  Future<void> setAutoSkip(bool v) => _prefs.setBool(_autoSkip, v);

  // Settings and collections added with the map-first redesign.
  String? getString(String key) => _prefs.getString(key);
  Future<void> setString(String key, String value) => _prefs.setString(key, value);
  bool? getBool(String key) => _prefs.getBool(key);
  Future<void> setBool(String key, bool value) => _prefs.setBool(key, value);
  int? getInt(String key) => _prefs.getInt(key);
  Future<void> setInt(String key, int? value) => value == null ? _prefs.remove(key) : _prefs.setInt(key, value);

  Object? getJson(String key) {
    try {
      final raw = _prefs.getString(key);
      return raw == null ? null : jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> setJson(String key, Object? value) => _prefs.setString(key, jsonEncode(value));
}
