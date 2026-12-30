// Finds the Chinese character touched on a PDF page (reading tool of the viewer's draw mode).
// The page is read once with ML Kit (on-device) and remembered while the viewer is open; when
// nothing is found at the touch, the area around it is read again, enlarged.
import 'dart:ui';

import 'package:flutter/services.dart' show rootBundle;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:pdfrx/pdfrx.dart';

import 'readings.dart';

ReadingDict? _dict;
Future<ReadingDict> readingDict() async => _dict ??= ReadingDict(await rootBundle.loadString('assets/readings.txt'));

/// A point of the unrotated page (fractions) on the page turned [turns] quarters clockwise.
Offset toShown(Offset p, int turns) => switch (turns % 4) {
      1 => Offset(1 - p.dy, p.dx),
      2 => Offset(1 - p.dx, 1 - p.dy),
      3 => Offset(p.dy, 1 - p.dx),
      _ => p,
    };
Offset fromShown(Offset p, int turns) => toShown(p, (4 - turns % 4) % 4);

/// The touched character: its reading, and where to write it.
class FoundReading {
  final String char, reading;
  final Offset center; // middle of the reading, fractions of the unrotated page
  final double size; // of the character, as a fraction of the page width
  FoundReading(this.char, this.reading, this.center, this.size);
}

class CharFinder {
  final _recognizer = TextRecognizer(script: TextRecognitionScript.chinese);
  final _pages = <String, Future<List<HanChar>>>{};

  static const _all = Rect.fromLTRB(0, 0, 1, 1);

  /// Reads the page (once). Called early, so the first touch doesn't have to wait.
  Future<List<HanChar>> prepare(PdfDocument doc, String key, int page, int turns) async {
    final id = '$key|$page|$turns';
    try {
      return await (_pages[id] ??= _read(doc.pages[page - 1], turns, _all, 3200));
    } catch (_) {
      _pages.remove(id); // try again at the next touch
      rethrow;
    }
  }

  /// [scale] = height of the reading compared to the character. [key] identifies the PDF; [at] = the touch in fractions of the unrotated page.
  Future<FoundReading?> find(PdfDocument doc, String key, int page, int turns, Offset at, double scale) async {
    final dict = await readingDict();
    final pg = doc.pages[page - 1];
    final whole = await prepare(doc, key, page, turns);
    final s = toShown(at, turns);
    final ratio = pg.height / pg.width;
    final sw = turns.isOdd ? ratio : 1.0, sh = turns.isOdd ? 1.0 : ratio; // shown size, page widths
    var chars = whole;
    var i = pickChar(chars, s.dx * sw, s.dy * sh);
    var odd = i >= 0 && chars[i].size > rowSize(chars, i) * 1.4;
    if (i < 0 || odd) {
      // nothing there, or two rows read as one: read only this row, enlarged
      final row = odd ? rowSize(chars, i) * 1.7 / sh : 0.1;
      final near = Rect.fromCenter(center: s, width: 0.5, height: row).intersect(_all);
      final again = await _read(pg, turns, near, 5600);
      final j = pickChar(again, s.dx * sw, s.dy * sh);
      if (j >= 0 && (i < 0 || again[j].size < chars[i].size)) {
        chars = again;
        i = j;
      }
    }
    if (i < 0) return null;
    final c = chars[i];
    final (row, k) = rowAround(chars, i);
    final reading = dict.best(row, k);
    if (reading == null) return null;
    final size = rowSize(chars, i);
    // the whole page knows the rows above and below, an enlarged strip doesn't
    final around = identical(chars, whole) ? chars : [...whole.where((o) => (o.cy - c.cy).abs() > size * 0.6), c];
    final y = readingY(around, around.indexOf(c), size, size * scale);
    final top = Offset(c.cx / sw, y.clamp(0.0, sh) / sh);
    return FoundReading(c.text, reading, fromShown(top, turns), size);
  }

  /// Reads [part] (fractions of the page as shown) with the page's long side at [longSide] px.
  Future<List<HanChar>> _read(PdfPage pg, int turns, Rect part, double longSide) async {
    final k = longSide / (pg.width > pg.height ? pg.width : pg.height);
    final fw = pg.width * k, fh = pg.height * k;
    final u = Rect.fromPoints(fromShown(part.topLeft, turns), fromShown(part.bottomRight, turns));
    final img = await pg.render(
        x: (u.left * fw).round(),
        y: (u.top * fh).round(),
        width: (u.width * fw).round(),
        height: (u.height * fh).round(),
        fullWidth: fw,
        fullHeight: fh,
        backgroundColor: 0xFFFFFFFF);
    if (img == null) throw Exception('The page could not be drawn');
    try {
      final r = await _recognizer.processImage(InputImage.fromBitmap(
          bitmap: img.pixels, width: img.width, height: img.height, rotation: 90 * (turns % 4)));
      final x0 = part.left * (turns.isOdd ? fh : fw), y0 = part.top * (turns.isOdd ? fw : fh);
      return [
        for (final b in r.blocks)
          for (final l in b.lines)
            for (final e in l.elements)
              for (final s in e.symbols)
                HanChar(s.text, (x0 + s.boundingBox.left) / fw, (y0 + s.boundingBox.top) / fw,
                    s.boundingBox.width / fw, s.boundingBox.height / fw),
      ];
    } finally {
      img.dispose();
    }
  }

  Future<void> close() => _recognizer.close();
}
