import 'dart:async';

import 'package:flutter/services.dart';

/// A Chromecast, Nest speaker or Cast-enabled TV on the Wi-Fi.
class CastDevice {
  const CastDevice({required this.id, required this.name, this.description = ''});
  final String id;
  final String name;
  final String description;

  @override
  bool operator ==(Object other) => other is CastDevice && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

/// What the Cast device is doing.
class CastStatus {
  const CastStatus({this.connected = false, this.device = '', this.playing = false, this.buffering = false});
  final bool connected;
  final String device;
  final bool playing;
  final bool buffering;
}

/// Google Cast, through the native side (Android). Null in tests and where there's no Cast.
abstract class Caster {
  Stream<List<CastDevice>> get devices;
  Stream<CastStatus> get status;
  Stream<String> get errors;
  Future<void> discover(bool on);
  Future<bool> connect(String id);
  Future<bool> load({required String url, required String title, String subtitle = '', String? art, String contentType = 'audio/mpeg'});
  Future<void> play();
  Future<void> pause();
  Future<void> disconnect();
}

class MethodChannelCaster implements Caster {
  MethodChannelCaster() {
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'devices':
          final list = call.arguments is List ? call.arguments as List : const [];
          _devices.add([
            for (final d in list.whereType<Map>()) CastDevice(id: '${d['id']}', name: '${d['name']}', description: '${d['description'] ?? ''}'),
          ]);
        case 'state':
          final m = call.arguments is Map ? call.arguments as Map : const {};
          _status.add(CastStatus(
            connected: m['connected'] == true,
            device: '${m['device'] ?? ''}',
            playing: m['playing'] == true,
            buffering: m['buffering'] == true,
          ));
        case 'error':
          _errors.add('${call.arguments}');
      }
      return null;
    });
  }

  static const _ch = MethodChannel('skyband/cast');
  final _devices = StreamController<List<CastDevice>>.broadcast();
  final _status = StreamController<CastStatus>.broadcast();
  final _errors = StreamController<String>.broadcast();

  @override
  Stream<List<CastDevice>> get devices => _devices.stream;
  @override
  Stream<CastStatus> get status => _status.stream;
  @override
  Stream<String> get errors => _errors.stream;

  Future<bool> _call(String m, [Object? a]) async {
    try {
      return await _ch.invokeMethod<bool>(m, a) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> discover(bool on) => _call('discover', on);
  @override
  Future<bool> connect(String id) => _call('connect', id);
  @override
  Future<bool> load({required String url, required String title, String subtitle = '', String? art, String contentType = 'audio/mpeg'}) =>
      _call('load', {'url': url, 'title': title, 'subtitle': subtitle, 'art': art, 'contentType': contentType});
  @override
  Future<void> play() => _call('play');
  @override
  Future<void> pause() => _call('pause');
  @override
  Future<void> disconnect() => _call('disconnect');
}

/// The MIME type Cast receivers want for a station's stream.
String castContentType(String codec, String url) {
  final c = codec.toUpperCase();
  if (c == 'HLS' || RegExp(r'\.m3u8(\?|$)', caseSensitive: false).hasMatch(url)) return 'application/x-mpegURL';
  if (c.startsWith('AAC')) return 'audio/aac';
  if (c == 'OGG') return 'audio/ogg';
  if (c == 'FLAC') return 'audio/flac';
  return 'audio/mpeg';
}
