import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/ambient.dart';
import 'package:skyband/services/now_playing.dart';
import 'package:skyband/ui/theme.dart';

Station _s(String url) => Station(id: url, name: 'x', url: url);

void main() {
  group('now playing sources (same rules as the web app)', () {
    test('SomaFM channel ids and KEXP', () {
      expect((nowPlayingSource(_s('https://ice1.somafm.com/groovesalad-128-mp3')) as SomaSource).channel, 'groovesalad');
      expect((nowPlayingSource(_s('https://ice2.somafm.com/dronezone-256-mp3')) as SomaSource).channel, 'dronezone');
      expect(nowPlayingSource(_s('https://kexp.streamguys1.com/kexp160.aac')), isA<KexpSource>());
      expect(nowPlayingSource(_s('https://stream.radioparadise.com/aac-128')), isNull);
      expect(nowPlayingSource(null), isNull);
    });
  });

  group('ambient synthesis', () {
    for (final l in AmbientLayer.values) {
      test('${l.label} is a valid looping 16-bit mono WAV with sound in it', () {
        final wav = synthesize(l, seconds: 2);
        final b = ByteData.sublistView(wav);
        expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
        expect(b.getUint16(22, Endian.little), 1); // mono
        expect(b.getUint32(24, Endian.little), 22050);
        expect(b.getUint16(34, Endian.little), 16);
        expect(b.getUint32(40, Endian.little), wav.length - 44);
        var peak = 0;
        for (var i = 44; i < wav.length; i += 2) {
          final v = b.getInt16(i, Endian.little).abs();
          if (v > peak) peak = v;
        }
        expect(peak, greaterThan(200), reason: 'not silent');
      });
    }
  });

  group('themes', () {
    test('six themes, Midnight first, readable text on every surface', () {
      expect(palettes.map((p) => p.id), ['midnight', 'daylight', 'onyx', 'mist', 'dial', 'graphite']);
      double lum(Color c) {
        double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
        return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
      }

      double contrast(Color a, Color b) {
        final la = lum(a), lb = lum(b);
        return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
      }

      for (final p in palettes) {
        expect(contrast(p.text, p.bg), greaterThan(7), reason: '${p.name} text');
        expect(contrast(p.muted, p.surface), greaterThan(4.5), reason: '${p.name} muted');
        expect(contrast(p.onAccent, p.accent), greaterThan(4.5), reason: '${p.name} on accent');
        expect(contrast(p.accent, p.bg), greaterThan(4.5), reason: '${p.name} accent text');
      }
      expect(paletteById('nope').id, 'midnight');
      expect(fontById('mono').family, 'monospace');
    });
  });
}
