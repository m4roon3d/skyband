import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/services/stream_format.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

/// Back-to-back MPEG-1 Layer III frames at [kbps] / 44.1 kHz with channel [mode] (0 stereo, 1 joint, 2 dual, 3 mono),
/// after some junk, as if the stream was joined mid-frame.
Uint8List mp3({required int mode, int kbps = 192, int frames = 5}) {
  const idx = {128: 9, 160: 10, 192: 11, 256: 13, 320: 14};
  final len = 144 * kbps * 1000 ~/ 44100;
  final out = BytesBuilder()..add([0x12, 0xFF, 0x00, 0x34, 0x56]);
  for (var f = 0; f < frames; f++) {
    final frame = Uint8List(len);
    frame[0] = 0xFF;
    frame[1] = 0xFB; // MPEG-1, Layer III, no CRC
    frame[2] = (idx[kbps]! << 4) | (0 << 2); // bitrate, 44.1 kHz, no padding
    frame[3] = mode << 6;
    out.add(frame);
  }
  return out.takeBytes();
}

/// ADTS AAC frames: [channels] (1 or 2), sample-rate index [sri] (4 = 44.1 kHz, 6 = 24 kHz).
Uint8List adts({required int channels, int sri = 4, int frames = 5, int len = 300}) {
  final out = BytesBuilder()..add([0x00, 0x11]);
  for (var f = 0; f < frames; f++) {
    final b = Uint8List(len);
    b[0] = 0xFF;
    b[1] = 0xF1; // MPEG-4, layer 0, no CRC
    b[2] = (1 << 6) | (sri << 2) | ((channels >> 2) & 1); // AAC LC
    b[3] = ((channels & 3) << 6) | ((len >> 11) & 3);
    b[4] = (len >> 3) & 0xFF;
    b[5] = ((len & 7) << 5) | 0x1F;
    b[6] = 0xFC;
    out.add(b);
  }
  return out.takeBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading the stream header', () {
    test('MP3 channel modes and bitrate', () {
      expect(detectStreamFormat(mp3(mode: 0))!.label, 'Stereo');
      final j = detectStreamFormat(mp3(mode: 1, kbps: 128))!;
      expect(j.label, 'Stereo (joint)');
      expect(j.bitrate, 128);
      expect(j.codec, 'MP3');
      expect(j.sampleRate, 44100);
      final m = detectStreamFormat(mp3(mode: 3))!;
      expect(m.label, 'Mono');
      expect(m.isStereo, isFalse);
      expect(detectStreamFormat(mp3(mode: 2))!.label, 'Dual mono');
    });

    test('AAC: stereo, mono, and HE-AAC v2 parametric stereo', () {
      expect(detectStreamFormat(adts(channels: 2))!.label, 'Stereo');
      expect(detectStreamFormat(adts(channels: 1))!.label, 'Mono');
      expect(detectStreamFormat(adts(channels: 1, sri: 6))!.label, 'Stereo (parametric)');
    });

    test('needs three frames in a row; noise or a lone header is not enough', () {
      expect(detectStreamFormat(Uint8List.fromList(List.generate(5000, (i) => (i * 37) & 0xFF))), isNull);
      expect(detectStreamFormat(mp3(mode: 3, frames: 1)), isNull);
      expect(detectStreamFormat(Uint8List(0)), isNull);
    });
  });

  test('the probe reads the start of the stream; HLS is skipped', () async {
    final client = MockClient.streaming((req, _) async => http.StreamedResponse(Stream.value(mp3(mode: 3, frames: 60)), 200, headers: {'content-type': 'audio/mpeg'}));
    expect((await StreamProbe(client: client).probe(st('a')))!.label, 'Mono');
    expect(await StreamProbe(client: client).probe(st('h', codec: 'HLS')), isNull);
  });

  test('Now Playing learns the format once the station plays, once per station', () async {
    var calls = 0;
    final client = MockClient.streaming((req, _) async {
      calls++;
      return http.StreamedResponse(Stream.value(mp3(mode: 1, frames: 60)), 200);
    });
    final player = FakePlayer();
    final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), formatProbe: StreamProbe(client: client));
    await s.init();
    await s.playFrom(s.stations, s.stations.first);
    expect(s.currentFormat, isNull);
    player.status.add(PlayerStatus.playing);
    await flush();
    await flush();
    expect(s.currentFormat!.label, 'Stereo (joint)');
    player.status.add(PlayerStatus.paused);
    player.status.add(PlayerStatus.playing);
    await flush();
    expect(calls, 1);
    s.dispose();
  });
}
