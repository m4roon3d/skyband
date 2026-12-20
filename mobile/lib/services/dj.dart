import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../models/place.dart';
import '../models/station.dart';
import 'agent.dart';

// =================================================================== the AI DJ

/// How chatty the DJ is.
enum DjMode { off, tour, always }

/// What the DJ says between songs (or when World Tour lands somewhere): one or two sentences.
String djPrompt({required Station station, String? song, String? previous, required String localTime, String? tourCity}) {
  final b = StringBuffer()
    ..writeln('Station: ${station.name}${station.place.isEmpty ? '' : ' (${station.place})'}')
    ..writeln('Local time there: $localTime');
  if (tourCity != null) b.writeln('The listener has just arrived here on a World Tour: $tourCity');
  if (previous != null) b.writeln('Song that just ended: $previous');
  if (song != null) b.writeln('Song starting now: $song');
  b.write('Write what the DJ says now.');
  return b.toString();
}

const djSystem = 'You are a warm, witty late-night radio DJ for skyband, a world radio app. Write one or two short spoken sentences '
    '(at most 35 words) to say over the start of a song: name the song and artist if given, add one small, true and interesting '
    'detail (the artist, the city, the time of day there), never invent facts you are unsure of. No emoji, no stage directions, '
    'no quotation marks. Plain words that sound natural read aloud.';

String cleanDjLine(String reply) => reply.replaceAll(RegExp(r'[*_#"“”]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Speaks a line; completes when it has finished. Implementations duck nothing themselves.
abstract class DjSpeaker {
  Future<void> speak(String text);
  Future<void> stop();
}

/// Gemini's text-to-speech voice (needs the Gemini key). Returns 24 kHz 16-bit mono PCM, played as a WAV.
class GeminiSpeaker implements DjSpeaker {
  GeminiSpeaker(this.key, {http.Client? client, this.voice = 'Puck'}) : _client = client ?? http.Client();
  final String key;
  final String voice;
  final http.Client _client;
  AudioPlayer? _p;

  static const models = ['gemini-2.5-flash-preview-tts', 'gemini-2.5-flash-tts'];

  Future<Uint8List> synth(String text) async {
    Object? last;
    for (final m in models) {
      final r = await _client
          .post(
            Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent'),
            headers: {'content-type': 'application/json', 'x-goog-api-key': key},
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': 'Say warmly, like a radio DJ: $text'},
                  ],
                },
              ],
              'generationConfig': {
                'responseModalities': ['AUDIO'],
                'speechConfig': {
                  'voiceConfig': {
                    'prebuiltVoiceConfig': {'voiceName': voice},
                  },
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 404) {
        last = 'no model $m';
        continue;
      }
      if (r.statusCode != 200) throw AgentException('Gemini voice error (${r.statusCode})');
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final data = (((j['candidates'] as List?)?.firstOrNull as Map?)?['content'] as Map?)?['parts'] as List?;
      final inline = data?.whereType<Map>().map((p) => p['inlineData']).whereType<Map>().firstOrNull;
      final b64 = inline?['data'];
      if (b64 is! String) throw const AgentException('Gemini gave no voice');
      return wavFromPcm(base64Decode(b64));
    }
    throw AgentException('Gemini voice unavailable ($last)');
  }

  @override
  Future<void> speak(String text) async {
    final wav = await synth(text);
    final f = File('${(await getTemporaryDirectory()).path}/skyband-dj.wav');
    await f.writeAsBytes(wav, flush: true);
    final p = _p ??= AudioPlayer();
    await p.setFilePath(f.path);
    await p.play(); // returns when playback completes
    await p.stop();
  }

  @override
  Future<void> stop() async => _p?.stop();
}

/// A WAV file around raw 16-bit little-endian PCM.
Uint8List wavFromPcm(List<int> pcm, {int rate = 24000, int channels = 1}) {
  final b = BytesBuilder();
  void u32(int v) => b.add([v & 255, (v >> 8) & 255, (v >> 16) & 255, (v >> 24) & 255]);
  void u16(int v) => b.add([v & 255, (v >> 8) & 255]);
  b.add(ascii.encode('RIFF'));
  u32(36 + pcm.length);
  b.add(ascii.encode('WAVEfmt '));
  u32(16);
  u16(1);
  u16(channels);
  u32(rate);
  u32(rate * channels * 2);
  u16(channels * 2);
  u16(16);
  b.add(ascii.encode('data'));
  u32(pcm.length);
  b.add(pcm);
  return b.takeBytes();
}

/// The phone's own text-to-speech: free and offline, the fallback (and the voice when there's no Gemini key).
class DeviceSpeaker implements DjSpeaker {
  final _tts = FlutterTts();
  bool _ready = false;

  @override
  Future<void> speak(String text) async {
    if (!_ready) {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setSpeechRate(0.5);
      _ready = true;
    }
    await _tts.speak(text);
  }

  @override
  Future<void> stop() async => _tts.stop();
}

/// Gemini's voice when it works, the phone's voice otherwise.
class DjVoice implements DjSpeaker {
  DjVoice(this.geminiKey);
  final String Function() geminiKey;
  final _device = DeviceSpeaker();
  GeminiSpeaker? _gemini;
  String _forKey = '';

  @override
  Future<void> speak(String text) async {
    final k = geminiKey();
    if (k.isNotEmpty) {
      if (_forKey != k) {
        _gemini = GeminiSpeaker(k);
        _forKey = k;
      }
      try {
        await _gemini!.speak(text);
        return;
      } catch (_) {/* fall back to the phone's voice */}
    }
    await _device.speak(text);
  }

  @override
  Future<void> stop() async {
    await _gemini?.stop();
    await _device.stop();
  }
}

// =================================================================== themed tours

class TourStop {
  const TourStop(this.place, this.note);
  final Place place;
  final String note;
}

class ThemedTour {
  const ThemedTour(this.title, this.stops);
  final String title;
  final List<TourStop> stops;
}

const themedTourSystem = 'You plan themed journeys for a world radio app: a route of real cities to listen to local radio in. '
    'Reply with JSON only: {"title": "2 to 5 words", "stops": [{"city": "", "country": "", "countryCode": "ISO alpha-2", '
    '"lat": 0.0, "lng": 0.0, "note": "one short sentence on why this stop fits the theme"}]}. '
    'Give 6 to 8 stops in a sensible travel order. Use cities big enough to have several radio stations. Accurate coordinates.';

ThemedTour? parseThemedTour(String reply, String theme) {
  final j = extractJson(reply);
  final raw = j?['stops'];
  if (raw is! List) return null;
  final stops = <TourStop>[];
  for (final s in raw.whereType<Map>()) {
    final lat = s['lat'], lng = s['lng'];
    final city = '${s['city'] ?? ''}'.trim();
    if (lat is! num || lng is! num || city.isEmpty || lat.abs() > 90 || lng.abs() > 180) continue;
    final cc = '${s['countryCode'] ?? ''}'.trim().toUpperCase();
    stops.add(TourStop(
      Place(city: city, country: '${s['country'] ?? ''}'.trim(), countryCode: RegExp(r'^[A-Z]{2}$').hasMatch(cc) ? cc : '', lat: lat.toDouble(), lng: lng.toDouble()),
      '${s['note'] ?? ''}'.trim(),
    ));
    if (stops.length == 10) break;
  }
  if (stops.length < 2) return null;
  final t = '${j?['title'] ?? ''}'.trim();
  return ThemedTour(t.isEmpty ? theme : t, stops);
}
