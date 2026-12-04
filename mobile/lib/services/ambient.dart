import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart' as ap;

/// The web app's ambient mixer (Soft Rain, Vinyl Warmth, Night Hum), synthesised on the phone:
/// a few seconds of generated sound per layer, looped under the radio. Nothing is downloaded.
enum AmbientLayer { rain, vinyl, hum }

extension AmbientLabel on AmbientLayer {
  String get label => switch (this) {
        AmbientLayer.rain => 'Soft Rain',
        AmbientLayer.vinyl => 'Vinyl Warmth',
        AmbientLayer.hum => 'Night Hum',
      };
}

const _rate = 22050;

/// 16-bit mono WAV, [seconds] long, with the same recipes as the web app's Web Audio buffers.
Uint8List synthesize(AmbientLayer layer, {int seconds = 4, int seed = 7}) {
  final n = _rate * seconds;
  final r = math.Random(seed);
  final d = Float64List(n);
  double w() => r.nextDouble() * 2 - 1;
  switch (layer) {
    case AmbientLayer.rain:
      // Pinkish noise, then a gentle band around 1 kHz.
      var b0 = 0.0, b1 = 0.0, b2 = 0.0, lp = 0.0, hp = 0.0, prev = 0.0;
      for (var i = 0; i < n; i++) {
        final x = w();
        b0 = 0.997 * b0 + x * 0.029;
        b1 = 0.985 * b1 + x * 0.032;
        b2 = 0.95 * b2 + x * 0.048;
        final v = (b0 + b1 + b2 + x * 0.015) * 0.45;
        lp += 0.25 * (v - lp);
        hp = 0.96 * (hp + lp - prev);
        prev = lp;
        d[i] = hp * 2.2;
      }
    case AmbientLayer.vinyl:
      // Quiet hiss with rare crackles, high-passed.
      var prev = 0.0, hp = 0.0;
      for (var i = 0; i < n; i++) {
        final v = w() * 0.025 + (r.nextDouble() > 0.9992 ? w() * 0.55 : 0);
        hp = 0.82 * (hp + v - prev);
        prev = v;
        d[i] = hp;
      }
    case AmbientLayer.hum:
      // Brown noise, low-passed: a soft room hum.
      var lo = 0.0, lp = 0.0;
      for (var i = 0; i < n; i++) {
        lo = (lo + 0.02 * w()) / 1.02;
        lp += 0.09 * (lo * 1.8 - lp);
        d[i] = lp * 3.0;
      }
  }
  // Short crossfade so the loop point doesn't click.
  final fade = _rate ~/ 10;
  for (var i = 0; i < fade; i++) {
    final t = i / fade;
    d[i] = d[i] * t + d[n - fade + i] * (1 - t);
  }
  final pcm = Int16List(n - fade);
  for (var i = 0; i < pcm.length; i++) {
    pcm[i] = (d[i].clamp(-1.0, 1.0) * 32767).round();
  }
  return _wav(pcm);
}

Uint8List _wav(Int16List pcm) {
  final dataLen = pcm.length * 2;
  final b = ByteData(44 + dataLen);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + dataLen, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, _rate, Endian.little);
  b.setUint32(28, _rate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  str(36, 'data');
  b.setUint32(40, dataLen, Endian.little);
  for (var i = 0; i < pcm.length; i++) {
    b.setInt16(44 + i * 2, pcm[i], Endian.little);
  }
  return b.buffer.asUint8List();
}

/// Volume per layer, 0 = off.
abstract class AmbientMixer {
  Future<void> setLevel(AmbientLayer layer, double volume);
  Future<void> stopAll();
}

class AudioplayersMixer implements AmbientMixer {
  final _players = <AmbientLayer, ap.AudioPlayer>{};
  bool _configured = false;

  Future<ap.AudioPlayer> _player(AmbientLayer l) async {
    if (!_configured) {
      _configured = true;
      // Mix under the radio instead of taking audio focus from it.
      await ap.AudioPlayer.global.setAudioContext(ap.AudioContextConfig(focus: ap.AudioContextConfigFocus.mixWithOthers).build());
    }
    final existing = _players[l];
    if (existing != null) return existing;
    final p = ap.AudioPlayer(playerId: 'skyband-ambient-${l.name}');
    await p.setReleaseMode(ap.ReleaseMode.loop);
    await p.setSource(ap.BytesSource(synthesize(l), mimeType: 'audio/wav'));
    _players[l] = p;
    return p;
  }

  @override
  Future<void> setLevel(AmbientLayer layer, double volume) async {
    try {
      if (volume <= 0.001) {
        await _players[layer]?.pause();
        return;
      }
      final p = await _player(layer);
      await p.setVolume(volume.clamp(0, 1));
      if (p.state != ap.PlayerState.playing) await p.resume();
    } catch (_) {/* ambient is a nicety: never break playback over it */}
  }

  @override
  Future<void> stopAll() async {
    for (final p in _players.values) {
      try {
        await p.pause();
      } catch (_) {}
    }
  }
}
