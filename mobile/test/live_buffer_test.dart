import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skyband/models/station.dart';
import 'package:skyband/services/live_buffer.dart';
import 'package:skyband/services/station_probe.dart';

List<int> metaBlock(String title) {
  final text = utf8.encode("StreamTitle='$title';");
  final blocks = (text.length + 15) ~/ 16;
  return [blocks, ...text, ...List.filled(blocks * 16 - text.length, 0)];
}

void main() {
  group('IcyDemuxer', () {
    test('strips metadata and reports titles, across chunk boundaries', () {
      final titles = <String>[];
      final d = IcyDemuxer(4, onTitle: titles.add);
      final raw = [1, 2, 3, 4, ...metaBlock('Artist - Song'), 5, 6, 7, 8, 0, 9, 10];
      final out = <int>[];
      for (var i = 0; i < raw.length; i += 3) {
        out.addAll(d.feed(raw.sublist(i, i + 3 > raw.length ? raw.length : i + 3)));
      }
      expect(out, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
      expect(titles, ['Artist - Song']);
    });

    test('no metaint: everything is audio', () {
      final d = IcyDemuxer(0, onTitle: (_) => fail('no titles'));
      expect(d.feed([1, 2, 3]), [1, 2, 3]);
    });
  });

  group('RingBuffer', () {
    test('keeps the newest bytes and reads by absolute position', () {
      final b = RingBuffer(5);
      b.append([1, 2, 3]);
      b.append([4, 5, 6, 7]);
      expect(b.total, 7);
      expect(b.start, 2);
      expect(b.read(0, 10), [3, 4, 5, 6, 7]); // the gone part is skipped
      expect(b.read(4, 2), [5, 6]);
      b.append(List.generate(12, (i) => i));
      expect(b.read(b.start, 10), [7, 8, 9, 10, 11]);
    });
  });

  test('only plain MP3/AAC streams go through the rewind memory', () {
    Station st(String url, [String codec = '']) => Station(id: url, name: 'x', url: url, codec: codec);
    expect(rewindEligible(st('https://a/stream', 'MP3')), isTrue);
    expect(rewindEligible(st('https://a/stream', 'AAC+')), isTrue);
    expect(rewindEligible(st('https://a/stream')), isTrue);
    expect(rewindEligible(st('https://a/live.m3u8')), isFalse);
    expect(rewindEligible(st('https://a/listen.pls')), isFalse);
    expect(rewindEligible(st('https://a/stream', 'OGG')), isFalse);
    expect(rewindEligible(st('https://a/stream.opus')), isFalse);
    expect(resumableContentType('audio/aacp'), isTrue);
    expect(resumableContentType('audio/ogg'), isFalse);
  });

  test('LiveFeed fills its memory, sends titles, and replays from behind live', () async {
    final ctl = StreamController<List<int>>();
    final titles = <String>[];
    final client = MockClient.streaming((req, _) async {
      expect(req.headers['Icy-MetaData'], '1');
      return http.StreamedResponse(ctl.stream, 200, headers: {'content-type': 'audio/mpeg', 'icy-metaint': '4', 'icy-br': '8'});
    });
    final f = LiveFeed(const Station(id: 's', name: 's', url: 'https://x/s'), client: () => client, onTitle: titles.add);
    f.begin();
    ctl.add([1, 2, 3, 4, ...metaBlock('A - B'), 5, 6, 7, 8, 0]);
    await f.ready;
    await pumpEventQueue();
    expect(f.total, 8);
    expect(titles, ['A - B']);
    expect(f.rewindable, isTrue);
    expect(f.bytesPerSecond, 1000); // 8 kbps
    final got = <int>[];
    final sub = f.readFrom(f.offsetBehind(const Duration(milliseconds: 3))).listen(got.addAll);
    await pumpEventQueue();
    expect(got, [6, 7, 8]); // 3 bytes = 3 ms at 1000 B/s
    ctl.add([9, 10]);
    await pumpEventQueue();
    expect(got, [6, 7, 8, 9, 10]);
    await sub.cancel();
    f.close();
    await ctl.close();
  });

  test('LiveFeed reports a failed first connection', () async {
    final client = MockClient((_) async => http.Response('nope', 404));
    final f = LiveFeed(const Station(id: 's', name: 's', url: 'https://x/s'), client: () => client);
    f.begin();
    await expectLater(f.ready, throwsA(anything));
    expect(f.closed, isTrue);
  });

  group('StationProber', () {
    test('normalises pasted text to a link', () {
      expect(StationProber.normalise('listen here: https://radio.example/live.mp3 thanks'), 'https://radio.example/live.mp3');
      expect(StationProber.normalise('radio.example:8000/stream'), 'http://radio.example:8000/stream');
      expect(StationProber.normalise('   '), isNull);
    });

    test('reads a playlist then the stream headers', () async {
      final client = MockClient.streaming((req, _) async {
        if (req.url.path.endsWith('.pls')) {
          return http.StreamedResponse(Stream.value(latin1.encode('[playlist]\nFile1=https://radio.example/live\nTitle1=X\n')), 200,
              headers: {'content-type': 'audio/x-scpls'});
        }
        return http.StreamedResponse(Stream.value([1, 2, 3]), 200,
            headers: {'content-type': 'audio/aacp', 'icy-name': 'Persian Vibe', 'icy-genre': 'Pop', 'icy-br': '128', 'icy-url': 'https://pv.example'});
      });
      final r = await StationProber(client: () => client).probe('https://radio.example/listen.pls');
      expect(r.url, 'https://radio.example/live');
      expect(r.name, 'Persian Vibe');
      expect(r.genre, 'Pop');
      expect(r.codec, 'AAC');
      expect(r.bitrate, 128);
      expect(r.homepage, 'https://pv.example');
    });

    test('a web page is explained, not added', () async {
      final client = MockClient((_) async => http.Response('<html></html>', 200, headers: {'content-type': 'text/html'}));
      await expectLater(StationProber(client: () => client).probe('https://radio.example/'), throwsA(isA<ProbeFailure>()));
    });
  });
}
