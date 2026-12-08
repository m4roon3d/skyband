import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../ui/theme.dart';

/// Makes station artwork for the lock screen and the home-screen widget.
abstract class ArtMaker {
  /// A PNG for [name] in [palette]'s colours. Null when it can't be made.
  Future<File?> make(String id, String name, SkyPalette palette);

  /// An album cover downloaded and rounded to match, for the home-screen widget. Null on failure.
  Future<File?> cover(Uri url);
}

/// Up to two letters from a station name: "Radio Paradise" → "RP", "KEXP 90.3" → "KE".
String stationInitials(String name) {
  const skip = {'radio', 'fm', 'am', 'the', 'and', 'de', 'la', 'le', 'el'};
  final words = name
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((w) => w.isNotEmpty && !RegExp(r'^\d').hasMatch(w))
      .toList();
  final keep = words.where((w) => !skip.contains(w.toLowerCase())).toList();
  final use = keep.length >= 2 ? keep : words;
  if (use.isEmpty) return '♪';
  if (use.length == 1) {
    final w = use.first;
    return (w.length >= 2 && w == w.toUpperCase() ? w.substring(0, 2) : w.substring(0, 1)).toUpperCase();
  }
  return (use[0].substring(0, 1) + use[1].substring(0, 1)).toUpperCase();
}

/// Draws a rounded tile: theme background, an accent aurora, radio-wave rings, the station's initials.
class CanvasArtMaker implements ArtMaker {
  CanvasArtMaker();

  static const size = 512;
  final _made = <String, File>{};

  @override
  Future<File?> make(String id, String name, SkyPalette p) async {
    final key = '${p.id}|$id|$name';
    final hit = _made[key];
    if (hit != null && hit.existsSync()) return hit;
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/art');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final png = await _draw(name, p);
      // A new name per tile: the lock screen caches artwork by its address.
      final file = File('${dir.path}/art_${key.hashCode.toUnsigned(32).toRadixString(16)}.png');
      await file.writeAsBytes(png, flush: true);
      _made[key] = file;
      _prune(dir);
      return file;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<File?> cover(Uri url) async {
    final key = 'cover|$url';
    final hit = _made[key];
    if (hit != null && hit.existsSync()) return hit;
    try {
      final r = await http.get(url).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200 || r.bodyBytes.length < 500) return null;
      final codec = await ui.instantiateImageCodec(r.bodyBytes, targetWidth: size, targetHeight: size);
      final frame = await codec.getNextFrame();
      const s = 512.0;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec, const ui.Rect.fromLTWH(0, 0, s, s));
      c.clipRRect(ui.RRect.fromRectAndRadius(const ui.Rect.fromLTWH(0, 0, s, s), const ui.Radius.circular(112)));
      c.drawImageRect(frame.image, ui.Rect.fromLTWH(0, 0, frame.image.width.toDouble(), frame.image.height.toDouble()),
          const ui.Rect.fromLTWH(0, 0, s, s), ui.Paint()..filterQuality = ui.FilterQuality.medium);
      final img = await rec.endRecording().toImage(size, size);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      frame.image.dispose();
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/art');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final file = File('${dir.path}/cover_${url.toString().hashCode.toUnsigned(32).toRadixString(16)}.png');
      await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
      _made[key] = file;
      _prune(dir);
      return file;
    } catch (_) {
      return null;
    }
  }

  void _prune(Directory dir) {
    try {
      final files = dir.listSync().whereType<File>().toList()..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      for (final f in files.skip(24)) {
        f.deleteSync();
        _made.removeWhere((_, v) => v.path == f.path);
      }
    } catch (_) {}
  }

  static Future<List<int>> _draw(String name, SkyPalette p) async {
    const s = 512.0;
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec, const ui.Rect.fromLTWH(0, 0, s, s));
    final tile = ui.RRect.fromRectAndRadius(const ui.Rect.fromLTWH(0, 0, s, s), const ui.Radius.circular(112));
    c.clipRRect(tile);
    c.drawRect(const ui.Rect.fromLTWH(0, 0, s, s), ui.Paint()..color = p.isDark ? p.bg : p.text);

    void glow(ui.Offset at, double r, ui.Color col, double a) => c.drawCircle(
          at,
          r,
          ui.Paint()
            ..shader = ui.Gradient.radial(at, r, [col.withValues(alpha: a), col.withValues(alpha: 0)]),
        );
    glow(const ui.Offset(s * 0.12, s * 0.08), s * 0.95, p.accent, 0.95);
    glow(const ui.Offset(s * 0.98, s * 0.95), s * 0.75, p.accent2, 0.75);

    final ring = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 9
      ..color = const ui.Color(0x2EFFFFFF);
    for (var i = 1; i <= 4; i++) {
      c.drawArc(ui.Rect.fromCircle(center: const ui.Offset(s * 0.86, s * 0.14), radius: 60.0 * i), math.pi * 0.5, math.pi * 0.5, false, ring);
    }
    c.drawCircle(const ui.Offset(s * 0.86, s * 0.14), 16, ui.Paint()..color = const ui.Color(0xCCFFFFFF));

    final initials = stationInitials(name);
    final big = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: ui.TextAlign.center, maxLines: 1))
      ..pushStyle(ui.TextStyle(
        color: const ui.Color(0xFFFFFFFF),
        fontSize: initials.length > 1 ? 196 : 236,
        fontWeight: ui.FontWeight.w800,
        letterSpacing: -6,
        shadows: const [ui.Shadow(color: ui.Color(0x55000000), blurRadius: 24, offset: ui.Offset(0, 8))],
      ))
      ..addText(initials);
    final para = big.build()..layout(const ui.ParagraphConstraints(width: s));
    c.drawParagraph(para, ui.Offset(0, (s - para.height) / 2 + 8));

    final mark = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: ui.TextAlign.center, maxLines: 1))
      ..pushStyle(ui.TextStyle(color: const ui.Color(0xCCFFFFFF), fontSize: 34, fontWeight: ui.FontWeight.w700, letterSpacing: 2))
      ..addText('skyband');
    final m = mark.build()..layout(const ui.ParagraphConstraints(width: s));
    c.drawParagraph(m, ui.Offset(0, s - m.height - 34));

    final img = await rec.endRecording().toImage(size, size);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  }
}
