import 'dart:io';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../ui/theme.dart';
import 'art.dart';

/// "Listen together": a 1080×1350 card (Instagram and WhatsApp friendly) of what's playing, in the theme's colours,
/// with the album cover when there is one. Shared alongside the link that opens the same station.
Future<File?> makeShareCard({
  required String station,
  required String place,
  String? song,
  Uri? cover,
  required SkyPalette palette,
}) async {
  try {
    const w = 1080.0, h = 1350.0;
    final p = palette;
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec, const ui.Rect.fromLTWH(0, 0, w, h));
    c.drawRect(const ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = p.bg);
    void glow(ui.Offset at, double r, ui.Color col, double a) =>
        c.drawCircle(at, r, ui.Paint()..shader = ui.Gradient.radial(at, r, [col.withValues(alpha: a), col.withValues(alpha: 0)]));
    glow(const ui.Offset(w * 0.1, h * 0.05), w * 0.9, p.accent, p.isDark ? 0.45 : 0.3);
    glow(const ui.Offset(w * 0.95, h * 0.9), w * 0.8, p.accent2, p.isDark ? 0.35 : 0.22);

    // Cover (or the station's initials tile).
    const art = ui.Rect.fromLTWH((w - 620) / 2, 170, 620, 620);
    final rr = ui.RRect.fromRectAndRadius(art, const ui.Radius.circular(64));
    ui.Image? img;
    if (cover != null) {
      try {
        final r = await http.get(cover).timeout(const Duration(seconds: 8));
        if (r.statusCode == 200 && r.bodyBytes.length > 500) {
          img = (await (await ui.instantiateImageCodec(r.bodyBytes, targetWidth: 620, targetHeight: 620)).getNextFrame()).image;
        }
      } catch (_) {}
    }
    c.drawRRect(rr.shift(const ui.Offset(0, 24)), ui.Paint()
      ..color = const ui.Color(0x55000000)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 40));
    c.save();
    c.clipRRect(rr);
    if (img != null) {
      c.drawImageRect(img, ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), art, ui.Paint()..filterQuality = ui.FilterQuality.medium);
    } else {
      c.drawRect(art, ui.Paint()..shader = ui.Gradient.linear(art.topLeft, art.bottomRight, [p.accent, p.accent2]));
      _text(c, stationInitials(station), 250, ui.FontWeight.w800, const ui.Color(0xFFFFFFFF), art.top + 150, w);
    }
    c.restore();

    var y = 860.0;
    y = _text(c, station, 64, ui.FontWeight.w800, p.text, y, w, maxLines: 2);
    if (song != null && song.isNotEmpty) y = _text(c, '♪ $song', 40, ui.FontWeight.w600, p.soft, y + 14, w, maxLines: 2);
    if (place.isNotEmpty) y = _text(c, place, 34, ui.FontWeight.w500, p.muted, y + 14, w);
    _text(c, 'Listen together on skyband', 34, ui.FontWeight.w700, p.accent, h - 150, w);
    _text(c, 'Open the link to tune in', 28, ui.FontWeight.w500, p.muted, h - 100, w);

    final out = await rec.endRecording().toImage(w.toInt(), h.toInt());
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    img?.dispose();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/skyband-listen-together.png');
    await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
    return file;
  } catch (_) {
    return null;
  }
}

double _text(ui.Canvas c, String t, double size, ui.FontWeight weight, ui.Color color, double y, double w, {int maxLines = 1}) {
  final b = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: ui.TextAlign.center, maxLines: maxLines, ellipsis: '…'))
    ..pushStyle(ui.TextStyle(color: color, fontSize: size, fontWeight: weight, height: 1.15))
    ..addText(t);
  final para = b.build()..layout(ui.ParagraphConstraints(width: w - 140));
  c.drawParagraph(para, ui.Offset(70, y));
  return y + para.height;
}
