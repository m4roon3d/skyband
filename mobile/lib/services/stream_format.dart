import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/station.dart';

/// What a stream actually carries, read from its first audio frames (not from the directory listing).
class StreamFormat {
  const StreamFormat({required this.codec, required this.channels, this.bitrate = 0, this.sampleRate = 0});

  /// MP3, MP2 or AAC.
  final String codec;

  /// stereo | joint | dual | mono | ps (HE-AAC v2 parametric stereo)
  final String channels;

  /// kbps (MP3/MP2 only), 0 when unknown.
  final int bitrate;
  final int sampleRate;

  bool get isStereo => channels != 'mono';

  /// Short label for Now Playing: "Stereo", "Stereo (joint)", "Mono"…
  String get label => switch (channels) {
        'stereo' => 'Stereo',
        'joint' => 'Stereo (joint)',
        'dual' => 'Dual mono',
        'ps' => 'Stereo (parametric)',
        _ => 'Mono',
      };

  /// Longer explanation for the info sheet.
  String get detail => switch (channels) {
        'stereo' => 'Full stereo: separate left and right channels.',
        'joint' => 'Stereo, encoded “joint”: left and right share what they have in common to save data. It sounds stereo.',
        'dual' => 'Two independent mono channels (often two languages).',
        'ps' => 'HE-AAC v2: one channel plus stereo cues the player rebuilds. Sounds stereo, a little narrower.',
        _ => 'The station sends one channel, so both ears get the same sound. The app can’t add stereo that isn’t there.',
      };
}

const _sr1 = [44100, 48000, 32000], _sr2 = [22050, 24000, 16000], _sr25 = [11025, 12000, 8000];
const _brV1L1 = [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448];
const _brV1L2 = [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384];
const _brV1L3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
const _brV2L1 = [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256];
const _brV2L23 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
const _aacSr = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350];

class _Mpeg {
  const _Mpeg(this.version, this.layer, this.bitrate, this.sampleRate, this.length, this.mode);
  final int version; // 1, 2, 25
  final int layer; // 1..3
  final int bitrate;
  final int sampleRate;
  final int length;
  final int mode; // 0 stereo, 1 joint, 2 dual, 3 mono
}

_Mpeg? _mpegAt(Uint8List b, int i) {
  if (i + 4 > b.length || b[i] != 0xFF || (b[i + 1] & 0xE0) != 0xE0) return null;
  final v = (b[i + 1] >> 3) & 3, l = (b[i + 1] >> 1) & 3;
  final bi = b[i + 2] >> 4, si = (b[i + 2] >> 2) & 3, pad = (b[i + 2] >> 1) & 1;
  if (v == 1 || l == 0 || bi == 0 || bi == 15 || si == 3) return null;
  final version = v == 3 ? 1 : (v == 2 ? 2 : 25);
  final layer = 4 - l;
  final table = version == 1 ? (layer == 1 ? _brV1L1 : layer == 2 ? _brV1L2 : _brV1L3) : (layer == 1 ? _brV2L1 : _brV2L23);
  final br = table[bi];
  final sr = (version == 1 ? _sr1 : version == 2 ? _sr2 : _sr25)[si];
  final int len;
  if (layer == 1) {
    len = (12 * br * 1000 ~/ sr + pad) * 4;
  } else if (layer == 3 && version != 1) {
    len = 72 * br * 1000 ~/ sr + pad;
  } else {
    len = 144 * br * 1000 ~/ sr + pad;
  }
  if (len < 24) return null;
  return _Mpeg(version, layer, br, sr, len, b[i + 3] >> 6);
}

class _Adts {
  const _Adts(this.sampleRate, this.channels, this.length, this.profile);
  final int sampleRate;
  final int channels;
  final int length;
  final int profile;
}

_Adts? _adtsAt(Uint8List b, int i) {
  if (i + 7 > b.length || b[i] != 0xFF || (b[i + 1] & 0xF6) != 0xF0) return null;
  final si = (b[i + 2] >> 2) & 0xF;
  if (si >= _aacSr.length) return null;
  final ch = ((b[i + 2] & 1) << 2) | (b[i + 3] >> 6);
  final len = ((b[i + 3] & 3) << 11) | (b[i + 4] << 3) | (b[i + 5] >> 5);
  if (len < 7 || ch == 0) return null;
  return _Adts(_aacSr[si], ch, len, b[i + 2] >> 6);
}

/// Finds three back-to-back audio frames and reads their channel layout. Null when it can't be sure.
StreamFormat? detectStreamFormat(Uint8List b) {
  for (var i = 0; i + 8 < b.length; i++) {
    if (b[i] != 0xFF) continue;
    final a = _adtsAt(b, i);
    if (a != null) {
      final n1 = _adtsAt(b, i + a.length);
      final n2 = n1 == null ? null : _adtsAt(b, i + a.length + n1.length);
      if (n1 != null && n2 != null && n1.sampleRate == a.sampleRate && n2.channels == a.channels) {
        // One channel at 24 kHz or less is almost always HE-AAC v2, which plays back in stereo.
        final ch = a.channels >= 2 ? 'stereo' : (a.sampleRate <= 24000 ? 'ps' : 'mono');
        return StreamFormat(codec: 'AAC', channels: ch, sampleRate: a.sampleRate);
      }
    }
    final m = _mpegAt(b, i);
    if (m != null) {
      final n1 = _mpegAt(b, i + m.length);
      final n2 = n1 == null ? null : _mpegAt(b, i + m.length + n1.length);
      if (n1 != null && n2 != null && n1.version == m.version && n1.layer == m.layer && n1.sampleRate == m.sampleRate && n2.sampleRate == m.sampleRate) {
        const modes = ['stereo', 'joint', 'dual', 'mono'];
        return StreamFormat(codec: m.layer == 3 ? 'MP3' : 'MP${m.layer}', channels: modes[m.mode], bitrate: m.bitrate, sampleRate: m.sampleRate);
      }
    }
  }
  return null;
}

/// Reads the first ~24 KB of a station's stream (a second, short connection) to find its real format.
/// HLS and other containers are skipped.
class StreamProbe {
  StreamProbe({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Future<StreamFormat?> probe(Station s, {int bytes = 24000}) async {
    if (s.isHls) return null;
    try {
      final req = http.Request('GET', Uri.parse(s.url))..headers['User-Agent'] = 'skyband';
      final res = await _client.send(req).timeout(const Duration(seconds: 8));
      if (res.statusCode >= 400) return null;
      final type = (res.headers['content-type'] ?? '').toLowerCase();
      if (type.contains('mpegurl') || type.contains('ogg') || type.contains('flac') || type.contains('html')) return null;
      final out = BytesBuilder(copy: false);
      final done = Completer<void>();
      final sub = res.stream.listen(
        (c) {
          out.add(c);
          if (out.length >= bytes && !done.isCompleted) done.complete();
        },
        onError: (Object _) {
          if (!done.isCompleted) done.complete();
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );
      await done.future.timeout(const Duration(seconds: 8), onTimeout: () {});
      unawaited(sub.cancel());
      return detectStreamFormat(out.takeBytes());
    } catch (_) {
      return null;
    }
  }
}
