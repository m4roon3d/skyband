import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skyband/services/agent.dart';
import 'package:skyband/services/dj.dart';
import 'package:skyband/services/player.dart';
import 'package:skyband/state/app_state.dart';

import 'fakes.dart';

class TextAi extends AiModel {
  TextAi(this.reply);
  String reply;
  final prompts = <String>[];
  @override
  String get name => 'Text';
  @override
  Future<String> ask(String system, String prompt, {int maxTokens = 500}) async {
    prompts.add(prompt);
    return reply;
  }

  @override
  Future<String> listen(Uint8List audio, String mime, String prompt) async => reply;
}

class FakeSpeaker implements DjSpeaker {
  final said = <String>[];
  @override
  Future<void> speak(String text) async => said.add(text);
  @override
  Future<void> stop() async {}
}

const tourJson = '{"title":"Silk Road","stops":['
    '{"city":"Xi\'an","country":"China","countryCode":"CN","lat":34.34,"lng":108.94,"note":"Where the road began."},'
    '{"city":"Samarkand","country":"Uzbekistan","countryCode":"UZ","lat":39.65,"lng":66.96,"note":"Blue domes and bazaars."},'
    '{"city":"Bad","country":"X","lat":200,"lng":0},'
    '{"city":"Istanbul","country":"Türkiye","countryCode":"TR","lat":41.01,"lng":28.98,"note":"Where it met Europe."}]}';

void main() {
  test('wav header wraps PCM', () {
    final w = wavFromPcm(List.filled(480, 0));
    expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(w.sublist(8, 12)), 'WAVE');
    expect(w.length, 44 + 480);
  });

  test('themed tour plans drop bad stops', () {
    final t = parseThemedTour(tourJson, 'silk road')!;
    expect(t.title, 'Silk Road');
    expect(t.stops.map((s) => s.place.city), ["Xi'an", 'Samarkand', 'Istanbul']);
    expect(t.stops.first.note, 'Where the road began.');
    expect(parseThemedTour('{"stops":[]}', 'x'), isNull);
  });

  test('dj lines lose markdown and quotes', () {
    expect(cleanDjLine('**"That was** Googoosh…"  '), 'That was Googoosh…');
  });

  group('app', () {
    late FakePlayer player;
    late TextAi ai;
    late FakeSpeaker voice;

    Future<AppState> make() async {
      player = FakePlayer();
      ai = TextAi('');
      voice = FakeSpeaker();
      final s = AppState(api: FakeApi(), player: player, store: await memoryStore(), ai: ai, djVoice: voice, random: Random(1));
      await s.init();
      return s;
    }

    test('a themed tour plays its stops in order with notes, then finishes', () async {
      final s = await make();
      ai.reply = tourJson;
      expect(await s.startThemedTour('Silk Road'), isTrue);
      expect(s.tourActive, isTrue);
      expect(s.place.city, "Xi'an");
      expect(s.tourNote, 'Where the road began.');
      await s.nextTourStop();
      expect(s.place.city, 'Samarkand');
      await s.nextTourStop();
      expect(s.place.city, 'Istanbul');
      await s.nextTourStop();
      expect(s.tourActive, isFalse);
      expect(s.themedTour, isNull);
      s.stopTour(silent: true);
    });

    test('the DJ talks every few songs, ducks the radio, and stays quiet when off', () async {
      final s = await make();
      await s.playFrom(s.stations, s.stations.first);
      player.status.add(PlayerStatus.playing);
      await flush();
      ai.reply = 'That was a good one. Here is Geese.';
      player.title.add('A - One');
      await pumpEventQueue();
      expect(voice.said, isEmpty, reason: 'DJ is off');
      s.setDjMode(DjMode.always);
      player.title.add('B - Two');
      await pumpEventQueue();
      expect(voice.said, ['That was a good one. Here is Geese.']);
      expect(player.volumes, containsAllInOrder([0.25, 1.0]));
      player.title.add('C - Three');
      await pumpEventQueue();
      expect(voice.said, hasLength(1), reason: 'not again so soon');
      expect(ai.prompts.last, contains('Song starting now: B — Two'));
    });
  });
}
