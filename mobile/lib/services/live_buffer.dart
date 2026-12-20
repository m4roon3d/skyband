import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import '../models/station.dart';

/// Rewind for live radio: skyband reads the station itself, keeps the last few minutes in memory, and
/// feeds the audio engine from that memory. Going back is just reading from further back.

/// Splits an Icecast/Shoutcast stream into audio and its "StreamTitle" metadata blocks.
class IcyDemuxer {
  IcyDemuxer(this.metaInt, {required this.onTitle}) : _audioLeft = metaInt;

  /// Audio bytes between metadata blocks (0: the stream has none).
  final int metaInt;
  final void Function(String title) onTitle;

  int _audioLeft;
  int _metaLeft = -1; // -1: next byte is the length byte; 0: in audio
  final _meta = BytesBuilder(copy: false);
  bool _inMeta = false;

  /// Returns just the audio in [chunk]; titles go to [onTitle].
  Uint8List feed(List<int> chunk) {
    if (metaInt <= 0) return chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    final out = BytesBuilder(copy: false);
    var i = 0;
    while (i < chunk.length) {
      if (!_inMeta && _audioLeft > 0) {
        final n = math.min(_audioLeft, chunk.length - i);
        out.add(Uint8List.sublistView(chunk is Uint8List ? chunk : Uint8List.fromList(chunk), i, i + n));
        _audioLeft -= n;
        i += n;
        if (_audioLeft == 0) {
          _inMeta = true;
          _metaLeft = -1;
        }
      } else if (_metaLeft == -1) {
        _metaLeft = chunk[i] * 16;
        i++;
        if (_metaLeft == 0) _endMeta();
      } else {
        final n = math.min(_metaLeft, chunk.length - i);
        _meta.add(chunk.sublist(i, i + n));
        _metaLeft -= n;
        i += n;
        if (_metaLeft == 0) _endMeta();
      }
    }
    return out.takeBytes();
  }

  void _endMeta() {
    final bytes = _meta.takeBytes();
    _inMeta = false;
    _metaLeft = -1;
    _audioLeft = metaInt;
    if (bytes.isEmpty) return;
    final text = utf8.decode(bytes, allowMalformed: true).replaceAll('\u0000', '');
    final m = RegExp(r"StreamTitle='(.*?)';", dotAll: true).firstMatch(text);
    if (m != null) onTitle(m.group(1)!.trim());
  }
}

/// The last [capacity] bytes of a stream, addressed by absolute position (bytes since connecting).
class RingBuffer {
  RingBuffer(this.capacity) : _b = Uint8List(capacity);
  final int capacity;
  final Uint8List _b;
  int total = 0;

  int get start => math.max(0, total - capacity);
  int get length => total - start;

  void append(List<int> d) {
    var src = d;
    if (src.length > capacity) {
      total += src.length - capacity;
      src = src.sublist(src.length - capacity);
    }
    var pos = total % capacity;
    var off = 0;
    while (off < src.length) {
      final n = math.min(capacity - pos, src.length - off);
      _b.setRange(pos, pos + n, src, off);
      off += n;
      pos = (pos + n) % capacity;
    }
    total += src.length;
  }

  /// Up to [max] bytes from absolute position [from] (moved up to [start] if that part is gone).
  Uint8List read(int from, int max) {
    final a = math.max(from, start);
    final n = math.min(max, total - a);
    if (n <= 0) return Uint8List(0);
    final out = Uint8List(n);
    var pos = a % capacity, off = 0;
    while (off < n) {
      final k = math.min(capacity - pos, n - off);
      out.setRange(off, off + k, _b, pos);
      off += k;
      pos = (pos + k) % capacity;
    }
    return out;
  }
}

/// Codecs a decoder can pick up from any point (frames resync), so playback can start mid-stream.
bool resumableContentType(String type) {
  final t = type.toLowerCase();
  return t.contains('mpeg') || t.contains('mp3') || t.contains('aac');
}

/// Stations worth reading through the buffer: plain MP3/AAC streams (not HLS, not playlists).
bool rewindEligible(Station s) {
  if (s.isHls) return false;
  final u = s.url.toLowerCase();
  if (!u.startsWith('http')) return false;
  if (RegExp(r'\.(m3u|pls|asx|xspf)(\?|$)').hasMatch(u)) return false;
  final c = s.codec.toUpperCase();
  if (c.isEmpty || c == 'UNKNOWN') return !RegExp(r'\.(ogg|opus|flac)(\?|$)').hasMatch(u);
  return c == 'MP3' || c.startsWith('AAC');
}

/// One station's connection and its memory. Reconnects quietly if the server drops the line.
class LiveFeed {
  LiveFeed(this.station, {this.minutes = 15, http.Client Function()? client, this.onTitle})
      : _client = client ?? http.Client.new {
    _ready.future.ignore(); // a feed closed before it connected isn't an error anyone needs to hear about
  }

  final Station station;
  final int minutes;
  final http.Client Function() _client;
  final void Function(String title)? onTitle;

  http.Client? _http;
  RingBuffer? _buf;
  bool closed = false;
  String contentType = 'audio/mpeg';
  int bytesPerSecond = 16000;
  final _ready = Completer<void>();
  Completer<void> _data = Completer<void>();
  int _failures = 0;

  /// Completes when the first connection answers with audio (or fails).
  Future<void> get ready => _ready.future;

  bool get rewindable => _buf != null && resumableContentType(contentType);
  int get total => _buf?.total ?? 0;
  int get start => _buf?.start ?? 0;

  /// How far back you can go right now.
  Duration get available => Duration(milliseconds: ((_buf?.length ?? 0) * 1000 / bytesPerSecond).round());

  /// Bytes between two absolute positions (the part still in memory).
  Uint8List readRange(int from, int to) => _buf?.read(from, to - from) ?? Uint8List(0);

  /// Absolute position [behind] the live edge.
  int offsetBehind(Duration behind) => math.max(start, total - (behind.inMilliseconds * bytesPerSecond / 1000).round());

  void begin() => unawaited(_connect());

  Future<void> _connect() async {
    while (!closed) {
      final c = _http = _client();
      try {
        final req = http.Request('GET', Uri.parse(station.url))
          ..headers['User-Agent'] = 'skyband-android/1.0'
          ..headers['Icy-MetaData'] = '1';
        final res = await c.send(req).timeout(const Duration(seconds: 15));
        if (res.statusCode >= 400) throw StateError('HTTP ${res.statusCode}');
        final type = res.headers['content-type'] ?? '';
        if (type.contains('text/html') || type.contains('mpegurl') || type.contains('scpls')) throw StateError('not an audio stream ($type)');
        if (type.isNotEmpty) contentType = type.split(';').first.trim();
        final br = int.tryParse((res.headers['icy-br'] ?? '').split(',').first.trim()) ?? 0;
        if (_buf == null) {
          bytesPerSecond = (br > 0 ? br : (station.bitrate > 0 ? station.bitrate : 128)) * 125;
          _buf = RingBuffer(math.min(minutes * 60 * bytesPerSecond, 40 * 1024 * 1024));
        }
        final demux = IcyDemuxer(int.tryParse(res.headers['icy-metaint'] ?? '') ?? 0, onTitle: (t) => onTitle?.call(t));
        if (!_ready.isCompleted) _ready.complete();
        await for (final chunk in res.stream) {
          if (closed) break;
          final audio = demux.feed(chunk);
          if (audio.isEmpty) continue;
          _buf!.append(audio);
          _failures = 0;
          _wake();
        }
      } catch (e) {
        if (!_ready.isCompleted) {
          _ready.completeError(e);
          close();
          return;
        }
      } finally {
        c.close();
      }
      if (closed) break;
      // The server hung up: try again a few times before giving up (readers then end, and the player reconnects).
      if (++_failures > 5) break;
      await Future<void>.delayed(Duration(seconds: 1 << (_failures - 1)));
    }
    close();
  }

  void _wake() {
    final d = _data;
    _data = Completer<void>();
    if (!d.isCompleted) d.complete();
  }

  /// Audio from absolute position [offset] onwards, then live as it arrives. Cancelling is immediate,
  /// even while waiting for new bytes (an async* generator would only notice at its next yield).
  Stream<List<int>> readFrom(int offset) {
    var at = offset;
    var cancelled = false;
    late final StreamController<List<int>> c;
    Future<void> pump() async {
      while (!cancelled && !closed) {
        // The player stopped reading (paused, buffer full): wait rather than pile bytes up in memory.
        if (c.isPaused) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          continue;
        }
        final b = _buf;
        if (b != null && at < b.total) {
          final chunk = b.read(at, 64 * 1024);
          at = math.max(at, b.start) + chunk.length;
          c.add(chunk);
          await Future<void>.delayed(Duration.zero);
        } else {
          await Future.any([_data.future, _cancelled.future]);
        }
      }
      if (!c.isClosed) await c.close();
    }

    c = StreamController<List<int>>(
      onListen: () => unawaited(pump()),
      onCancel: () {
        cancelled = true;
        _wakeReaders();
      },
    );
    return c.stream;
  }

  Completer<void> _cancelled = Completer<void>();
  void _wakeReaders() {
    final x = _cancelled;
    _cancelled = Completer<void>();
    if (!x.isCompleted) x.complete();
  }

  void close() {
    if (closed) return;
    closed = true;
    _http?.close();
    _wake();
    _wakeReaders();
    if (!_ready.isCompleted) _ready.completeError(StateError('closed'));
  }
}

/// Keeps one [LiveFeed], for the station being played.
class LiveHub {
  LiveHub({this.client, this.onTitle});
  final http.Client Function()? client;
  void Function(Station s, String title)? onTitle;
  LiveFeed? feed;

  LiveFeed feedFor(Station s) {
    final f = feed;
    if (f != null && f.station.id == s.id && !f.closed) return f;
    f?.close();
    final n = feed = LiveFeed(s, client: client, onTitle: (t) => onTitle?.call(s, t));
    n.begin();
    return n;
  }

  LiveFeed? feedOf(Station s) {
    final f = feed;
    return f != null && f.station.id == s.id && !f.closed ? f : null;
  }

  void closeAll() {
    feed?.close();
    feed = null;
  }
}

// StreamAudioSource is marked experimental in just_audio; it has been stable since 0.9 and is the documented way to feed bytes.
// ignore_for_file: experimental_member_use

/// What just_audio plays for an eligible station: the [LiveHub]'s memory from [behind] the live edge.
class LiveTapSource extends StreamAudioSource {
  LiveTapSource(this.station, this.hub, {this.behind = Duration.zero}) : super(tag: station.id);
  final Station station;
  final LiveHub hub;
  final Duration behind;
  int? _origin;
  LiveFeed? _originFeed;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final f = hub.feedFor(station);
    await f.ready;
    if (!identical(f, _originFeed)) {
      // A small lead at the live edge so playback starts at once instead of waiting for fresh bytes.
      final lead = behind == Duration.zero && f.total > 0 ? const Duration(seconds: 2) : Duration.zero;
      _origin = f.offsetBehind(behind + lead);
      _originFeed = f;
    }
    final origin = _origin!;
    final from = origin + (start ?? 0);
    return StreamAudioResponse(
      sourceLength: null,
      contentLength: null,
      offset: start ?? 0,
      stream: f.readFrom(from),
      contentType: f.contentType,
      rangeRequestsSupported: false,
    );
  }
}
