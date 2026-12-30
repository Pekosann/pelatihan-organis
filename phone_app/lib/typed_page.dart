// Lays out and draws a typed song, as jianpu (lines under the numbers, "–" for a held beat) or as
// Parnumation (lines above the numbers, "." for a held note), on the screen and in the PDF.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'typed_song.dart';

/// Font of the page; null = the font of Android. Only the picture tests set it.
String? pageFont;
List<String>? pageFontFallback;

class PageColors {
  final Color ink, chord, faint, cursor, mark;
  const PageColors(this.ink, this.chord, this.faint, this.cursor, this.mark);
  static const paper = PageColors(
      Color(0xFF000000), Color(0xFFC62828), Color(0xFF9E9E9E), Color(0xFF1565C0), Color(0x331565C0));
}

/// What is drawn for one event.
class Cell {
  final int index;
  final Ev ev;
  String glyph; // '1'-'7', '0', '–', '.', or '' for bars, texts and new lines
  int lines; // lines under / over it
  int octave, alter;
  bool tied; // jianpu: a held note written as a number again, tied to the one before it
  double x = 0, w = 0;
  Cell(this.index, this.ev, this.glyph, {this.lines = 0, this.octave = 0, this.alter = 0, this.tied = false});
  double get mid => x + w / 2;
}

class SongRow {
  final List<Cell> cells;
  final String heading; // "Reff:" at the start of the line, on a line of its own
  double top = 0, height = 0;
  double headingH = 0, labelH = 0, chordH = 0;
  double base = 0; // baseline of the numbers, from the top of the row
  double lyricTop = 0;
  List<int> verses = [];
  SongRow(this.cells, this.heading);
}

class SongLayout {
  final TypedSong song;
  final double width, scale;
  final List<SongRow> rows = [];
  final List<Cell> cells = [];
  final Map<int, SongRow> rowOf = {}; // event -> row
  late double headerH;
  late List<int> _groups;
  double height = 0;

  double get cap => 17 * scale; // height of a number
  double get digitW => 12 * scale;
  double get lyricSize => 16 * scale;
  double get chordSize => 15 * scale;

  final _texts = <String, TextPainter>{};

  TextPainter text(String s, double size, Color color, {FontWeight? weight, String? font, FontStyle? style}) =>
      _texts.putIfAbsent('$s|$size|${color.toARGB32()}|$weight|$font|$style', () {
        return TextPainter(
          text: TextSpan(
              text: s, style: TextStyle(fontSize: size, color: color, fontWeight: weight, fontFamily: font ?? pageFont, fontFamilyFallback: pageFontFallback, fontStyle: style)),
          textDirection: TextDirection.ltr,
        )..layout();
      });

  double _w(String s, double size, {FontWeight? weight}) => text(s, size, const Color(0xFF000000), weight: weight).width;

  SongLayout(this.song, this.width, {this.scale = 1}) {
    _groups = lineGroups(song);
    _makeCells();
    headerH = _headerHeight();
    _makeRows();
    var y = headerH;
    for (final r in rows) {
      _heights(r);
      r.top = y;
      y += r.height;
    }
    height = y;
  }

  // -------------------------------------------------------------- header

  String get keyLine => '1=${prettyKey(song.key)}${song.time.isEmpty ? '' : '   ${song.time}'}';

  double _headerHeight() => ((song.title.isEmpty ? 0 : 34) + 30) * scale;

  void paintHeader(Canvas c, PageColors k) {
    var y = 0.0;
    if (song.title.isNotEmpty) {
      final t = text(song.title, 24 * scale, k.ink, weight: FontWeight.w700);
      final fit = math.min(1.0, width / t.width);
      c.save();
      c.translate((width - t.width * fit) / 2, 0);
      c.scale(fit);
      t.paint(c, Offset.zero);
      c.restore();
      y = 34 * scale;
    }
    text(keyLine, 15 * scale, k.ink).paint(c, Offset(0, y));
    if (song.composer.isNotEmpty) {
      final t = text(song.composer, 14 * scale, k.ink);
      t.paint(c, Offset(width - t.width, y));
    }
  }

  // -------------------------------------------------------------- what to draw

  void _makeCells() {
    Ev? note;
    Cell? drawn; // the last number / dash / dot of the note
    var newBar = false;
    for (var i = 0; i < song.events.length; i++) {
      final e = song.events[i];
      final Cell c;
      switch (e.kind) {
        case Kind.note:
          note = e;
          c = Cell(i, e, '${e.degree}', lines: e.level, octave: e.octave, alter: e.alter);
        case Kind.rest:
          note = null;
          c = Cell(i, e, '0', lines: e.level);
        case Kind.hold:
          if (song.parnumation || note == null) {
            c = Cell(i, e, '.', lines: e.level);
          } else if (!newBar && !e.triplet && drawn != null && drawn.glyph != '.' && drawn.glyph != '–' &&
              e.level == drawn.lines + 1) {
            c = Cell(i, e, '.', lines: drawn.lines); // dotted: the line goes on to the next number
          } else if (!newBar && !e.triplet && e.level == 0 && drawn != null && drawn.lines == 0 && drawn.glyph != '.') {
            c = Cell(i, e, '–');
          } else {
            c = Cell(i, e, '${note.degree}', lines: e.level, octave: note.octave, alter: note.alter, tied: true);
          }
        default:
          c = Cell(i, e, '');
          if (e.kind == Kind.bar || e.kind == Kind.lineBreak) newBar = true;
      }
      if (e.timed) {
        drawn = c;
        newBar = false;
      }
      cells.add(c);
    }
  }

  // -------------------------------------------------------------- lines

  double _barW(Bar b) => switch (b) { Bar.single => 2, Bar.double => 6, Bar.end => 8, _ => 14 } * scale;

  double _widthOf(Cell c) => switch (c.ev.kind) {
        Kind.bar => _barW(c.ev.bar),
        Kind.lineBreak || Kind.text => 0,
        _ => c.glyph == '.' ? 5 * scale : digitW + (c.alter != 0 && !song.parnumation ? 6 * scale : 0),
      };

  /// White space after a cell; also how much of the spare width it gets.
  double _gap(Cell c) => switch (c.ev.kind) {
        Kind.bar => 12.0,
        Kind.lineBreak || Kind.text => 0.0,
        _ when _dotAfter(c) => 4.0, // jianpu: the dot belongs to its number
        _ => const [20.0, 13.0, 9.0, 7.0][c.lines.clamp(0, 3)],
      } * scale;

  bool _dotAfter(Cell c) => !song.parnumation && c.index + 1 < cells.length && cells[c.index + 1].glyph == '.';

  /// Place cells from [from] until the width is full. Returns the end (exclusive).
  int _place(int from, int to, double indent) {
    var x = indent;
    final lyricEnd = <int, double>{};
    var chordEnd = -1e9, labelEnd = -1e9;
    var lastBar = -1;
    for (var i = from; i < to; i++) {
      final c = cells[i];
      c.w = _widthOf(c);
      if (c.ev.chord.isNotEmpty) x = math.max(x, chordEnd + 8 * scale);
      if (c.ev.kind == Kind.text) x = math.max(x, labelEnd + 10 * scale);
      for (final MapEntry(key: v, value: s) in c.ev.lyrics.entries) {
        final half = _w(s, lyricSize) / 2;
        x = math.max(x, (lyricEnd[v] ?? (indent - 5 * scale)) + 5 * scale + half - c.w / 2);
      }
      if (c.ev.kind == Kind.lineBreak) {
        c.x = math.min(x, width);
        continue;
      }
      c.x = x;
      var right = x + c.w;
      if (c.ev.chord.isNotEmpty) {
        chordEnd = x + _w(prettyChord(c.ev.chord), chordSize, weight: FontWeight.w700);
        right = math.max(right, chordEnd);
      }
      if (c.ev.kind == Kind.text) labelEnd = x + _w(c.ev.text, 14 * scale);
      for (final MapEntry(key: v, value: s) in c.ev.lyrics.entries) {
        lyricEnd[v] = c.mid + _w(s, lyricSize) / 2;
        right = math.max(right, lyricEnd[v]!);
      }
      if (right > width && i > from) {
        // break after the last bar, or here if one measure is wider than the page
        return lastBar > from ? lastBar + 1 : i;
      }
      if (c.ev.kind == Kind.bar && c.ev.bar != Bar.open) lastBar = i;
      if (c.ev.kind == Kind.bar && c.ev.bar == Bar.open && lastBar != i - 1 && i > from) lastBar = i - 1;
      x += c.w + _gap(c);
    }
    return to;
  }

  void _makeRows() {
    final manyVerses = song.verses > 1;
    var from = 0;
    while (from < cells.length) {
      var brk = from;
      while (brk < cells.length && cells[brk].ev.kind != Kind.lineBreak) {
        brk++;
      }
      final hardEnd = brk < cells.length ? brk + 1 : brk;
      // "Reff:" at the start of a line
      var first = from;
      final head = <String>[];
      while (first < brk && cells[first].ev.kind == Kind.text) {
        head.add(cells[first].ev.text);
        first++;
      }
      final indent = manyVerses && cells.sublist(from, hardEnd).any((c) => c.ev.lyrics.isNotEmpty) ? 24 * scale : 0.0;
      var end = _place(first, hardEnd, indent);
      if (end <= first && first < hardEnd) end = first + 1;
      final row = SongRow(cells.sublist(from, end), head.join('  '));
      final auto = end < hardEnd;
      _justify(row, auto);
      rows.add(row);
      for (var i = from; i < end; i++) {
        rowOf[i] = row;
      }
      from = end;
    }
    if (rows.isEmpty || cells.last.ev.kind == Kind.lineBreak) rows.add(SongRow([], ''));
  }

  /// Fill the width of the page, unless the line is clearly shorter.
  void _justify(SongRow row, bool auto) {
    final list = [for (final c in row.cells) if (c.w > 0) c];
    if (list.length < 2) return;
    var right = 0.0;
    for (final c in list) {
      right = math.max(right, c.x + c.w);
      for (final s in c.ev.lyrics.values) {
        right = math.max(right, c.mid + _w(s, lyricSize) / 2);
      }
      if (c.ev.chord.isNotEmpty) {
        right = math.max(right, c.x + _w(prettyChord(c.ev.chord), chordSize, weight: FontWeight.w700));
      }
    }
    final spare = width - right;
    if (spare <= 0 || (!auto && right < width * 0.72)) return;
    var weight = 0.0;
    for (final c in list.take(list.length - 1)) {
      weight += _gap(c);
    }
    var shift = 0.0;
    for (final c in row.cells) {
      c.x += shift;
      if (c.w > 0 && c != list.last) shift += spare * _gap(c) / weight;
    }
  }

  double get _above => (song.parnumation ? 27 : 20) * scale;
  double get _below => (song.parnumation ? 17 : 20) * scale;

  void _heights(SongRow r) {
    final used = <int>{};
    var chords = false, labels = false;
    var started = false;
    for (final c in r.cells) {
      used.addAll(c.ev.lyrics.keys);
      chords = chords || c.ev.chord.isNotEmpty;
      if (c.ev.kind != Kind.text) started = true;
      if (c.ev.kind == Kind.text && started) labels = true;
    }
    r.verses = used.toList()..sort();
    r.headingH = r.heading.isEmpty ? 0 : 26 * scale;
    r.labelH = labels ? 20 * scale : 0;
    r.chordH = chords ? 19 * scale : 0;
    if (song.parnumation && r.cells.any((c) => c.ev.triplet)) r.labelH += 8 * scale;
    r.base = 4 * scale + r.headingH + r.labelH + r.chordH + _above + cap;
    r.lyricTop = r.base + _below;
    r.height = r.lyricTop + r.verses.length * lyricSize * 1.4 + 12 * scale;
  }

  // -------------------------------------------------------------- touch

  /// The event at [p], or null when the touch is beside all of them.
  int? eventAt(Offset p) {
    final r = _rowAt(p.dy);
    if (r == null) return null;
    Cell? best;
    var d = 26.0 * math.max(1, scale);
    for (final c in r.cells) {
      if (c.ev.kind == Kind.lineBreak) continue;
      final dx = c.ev.kind == Kind.text
          ? (r.heading.isNotEmpty && c == r.cells.first && p.dy < r.top + r.headingH ? 0.0 : (p.dx - c.x).abs() + 14)
          : math.max(0.0, (p.dx - c.mid).abs() - c.w / 2);
      if (dx < d) {
        d = dx;
        best = c;
      }
    }
    return best?.index;
  }

  /// Where the cursor goes for a touch at [p] that hits no event.
  int cursorAt(Offset p) {
    final r = _rowAt(p.dy);
    if (r == null || r.cells.isEmpty) return song.events.length;
    for (final c in r.cells) {
      if (c.ev.kind == Kind.lineBreak || (c.ev.kind != Kind.text && c.mid > p.dx)) return c.index;
    }
    return r.cells.last.index + 1;
  }

  SongRow? _rowAt(double y) {
    for (final r in rows) {
      if (y < r.top + r.height) return y >= headerH - 10 ? r : null;
    }
    return rows.last;
  }

  /// Row and x of the cursor.
  (SongRow, double) cursorPlace(int cursor) {
    final before = cursor > 0 ? cells[cursor - 1] : null;
    if (before != null && before.ev.kind != Kind.lineBreak) {
      return (rowOf[before.index]!, before.x + before.w + (before.w == 0 ? 0 : math.min(6 * scale, _gap(before) / 2)));
    }
    if (cursor < cells.length) return (rowOf[cursor]!, cells[cursor].x - 5 * scale);
    return (rows.last, 0);
  }

  // -------------------------------------------------------------- drawing

  void paintRow(Canvas canvas, SongRow r, PageColors k, {bool editing = false, int? cursor, int? marked}) {
    final line = Paint()
      ..color = k.ink
      ..strokeWidth = 1.5 * scale
      ..style = PaintingStyle.stroke;
    final fill = Paint()..color = k.ink;
    final base = r.top + r.base;
    final top = base - cap;

    if (r.heading.isNotEmpty) {
      text(r.heading, 16 * scale, k.ink, weight: FontWeight.w700).paint(canvas, Offset(0, r.top + 4 * scale));
    }
    var started = false;
    for (final c in r.cells) {
      final e = c.ev;
      if (e.kind != Kind.text) started = true;
      if (c.index == marked) {
        canvas.drawRRect(
            RRect.fromLTRBR(c.x - 6 * scale, top - _above * 0.7, c.x + math.max(c.w, 4) + 6 * scale,
                base + _below * 0.7, Radius.circular(5 * scale)),
            Paint()..color = k.mark);
      }
      if (e.chord.isNotEmpty) {
        text(prettyChord(e.chord), chordSize, k.chord, weight: FontWeight.w700)
            .paint(canvas, Offset(c.x, base - cap - _above - r.chordH));
      }
      switch (e.kind) {
        case Kind.text when started:
          text(e.text, 14 * scale, k.ink, style: FontStyle.italic)
              .paint(canvas, Offset(c.x, base - cap - _above - r.chordH - r.labelH));
        case Kind.lineBreak when editing:
          text('↵', 13 * scale, k.faint).paint(canvas, Offset(math.min(c.x, width + 2 * scale), base - 14 * scale));
        case Kind.bar:
          _paintBar(canvas, e.bar, c.x, top, base, k);
        case Kind.note || Kind.rest || Kind.hold:
          _paintGlyph(canvas, c, base, k, fill);
        default:
      }
    }
    _paintLines(canvas, r, top, base, line);
    _paintSlurs(canvas, r, top, base, line);
    _paintTriplets(canvas, r, top, line, k);
    _paintLyrics(canvas, r, k);

    if (cursor != null) {
      final (cr, x) = cursorPlace(cursor);
      if (identical(cr, r)) {
        canvas.drawLine(
            Offset(x, top - _above * 0.6),
            Offset(x, base + _below * 0.5),
            Paint()
              ..color = k.cursor
              ..strokeWidth = 2.5 * scale
              ..strokeCap = StrokeCap.round);
      }
    }
  }

  void _paintGlyph(Canvas canvas, Cell c, double base, PageColors k, Paint fill) {
    if (c.glyph == '.') {
      // jianpu: a dot half way up beside the number; Parnumation: a dot on the line
      final y = song.parnumation ? base - 2 * scale : base - cap * 0.38;
      canvas.drawCircle(Offset(c.mid, y), 2.1 * scale, fill);
      return;
    }
    if (c.glyph == '–') {
      canvas.drawRect(Rect.fromCenter(center: Offset(c.mid, base - cap * 0.45), width: digitW, height: 2 * scale), fill);
      return;
    }
    // cap height: 0.629 em in Parnumation4, 0.711 em in Roboto
    final digit = song.parnumation
        ? text(c.glyph, cap / 0.629, k.ink, font: 'Parnumation4')
        : text(c.glyph, cap / 0.711, k.ink, weight: FontWeight.w500);
    final baseline = digit.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final numberMid = c.x + c.w - digitW / 2;
    digit.paint(canvas, Offset(numberMid - digit.width / 2, base - baseline));
    if (c.alter != 0) {
      if (song.parnumation) {
        // a stroke through the number: up = sharp, down = flat
        final up = c.alter > 0 ? 1 : -1;
        final p = Paint()
          ..color = k.ink
          ..strokeWidth = 1.6 * scale;
        final a = Offset(digitW * 0.72, cap * 0.62 * up);
        final m = Offset(numberMid, base - cap / 2);
        canvas.drawLine(Offset(m.dx - a.dx, m.dy + a.dy), Offset(m.dx + a.dx, m.dy - a.dy), p);
      } else {
        final t = text(c.alter > 0 ? '♯' : '♭', cap * 0.85, k.ink);
        t.paint(canvas, Offset(c.x + 3 * scale - t.width / 2, base - cap - t.height * 0.35));
      }
    }
    for (var i = 0; i < c.octave.abs(); i++) {
      final y = c.octave > 0
          ? base - cap - (4.5 + 5 * i) * scale
          : base + (4.5 + 5 * i + (song.parnumation ? 0 : 4 * c.lines)) * scale;
      canvas.drawCircle(Offset(numberMid, y), 1.8 * scale, fill);
    }
  }

  /// y of line [n] (from 1), next to the numbers.
  double _lineY(int n, double top, double base) =>
      song.parnumation ? top - (20 - 4 * (n - 1)) * scale : base + (4 + 4 * (n - 1)) * scale;

  void _paintLines(Canvas canvas, SongRow r, double top, double base, Paint line) {
    final timed = [for (final c in r.cells) if (c.ev.timed || c.ev.kind == Kind.bar) c];
    for (var n = 1; n <= 3; n++) {
      Cell? a, b;
      void draw() {
        if (a == null) return;
        final y = _lineY(n, top, base);
        canvas.drawLine(Offset(a!.x - 1 * scale, y), Offset(b!.x + b!.w + 1 * scale, y), line);
        a = b = null;
      }

      for (final c in timed) {
        if (!c.ev.timed || c.lines < n) {
          draw();
          continue;
        }
        if (a != null && _groups[a!.index] != _groups[c.index]) draw();
        a ??= c;
        b = c;
      }
      draw();
    }
  }

  void _arc(Canvas canvas, double x1, double x2, double y, double up, Paint line) {
    if (x2 - x1 < 4 * scale) x2 = x1 + 4 * scale;
    final h = math.min(8.0 * scale, 4 * scale + (x2 - x1) * 0.06) * up;
    final dx = math.min((x2 - x1) * 0.25, 14 * scale);
    canvas.drawPath(
        Path()
          ..moveTo(x1, y)
          ..cubicTo(x1 + dx, y - h * 1.3, x2 - dx, y - h * 1.3, x2, y),
        line);
  }

  /// Slurs between typed notes and jianpu ties; one arc over the whole run, cut at line ends.
  void _paintSlurs(Canvas canvas, SongRow r, double top, double base, Paint line) {
    final up = song.parnumation ? -1.0 : 1.0;
    double yOf(Iterable<Cell> run) {
      final dots = run.fold(0, (m, c) => math.max(m, up > 0 ? c.octave : -c.octave));
      return up > 0 ? top - (3 + 5 * dots) * scale : base + (5 + 5 * dots) * scale;
    }

    if (r.cells.isEmpty) return;
    final lo = r.cells.first.index, hi = r.cells.last.index;
    double numX(Cell c) => c.x + c.w - digitW / 2;
    void draw(int a, int b) {
      if (b < lo || a > hi) return;
      final from = a < lo ? 0.0 : numX(cells[a]) + 1 * scale;
      final to = b > hi ? math.min(width, r.cells.last.x + r.cells.last.w + 8 * scale) : numX(cells[b]) - 1 * scale;
      final inside = [for (final c in r.cells) if (c.index >= a && c.index <= b && c.ev.timed) c];
      _arc(canvas, a < lo ? (inside.isEmpty ? 0 : math.max(0, inside.first.x - 12 * scale)) : from, to, yOf(inside), up, line);
    }

    int? start, prev;
    int? lastDrawn; // last number of the note, for ties
    for (final c in cells) {
      final e = c.ev;
      if (!e.timed) continue;
      if (c.tied && lastDrawn != null) draw(lastDrawn, c.index);
      if (c.glyph != '.' && c.glyph != '–') lastDrawn = c.index;
      if (e.kind == Kind.hold) continue;
      if (start != null && (e.kind == Kind.rest || !e.join)) {
        draw(start, e.kind == Kind.rest ? prev! : c.index);
        start = null;
      } else if (start == null && e.join && e.kind == Kind.note) {
        start = c.index;
      }
      prev = c.index;
    }
    // the next note still has to be typed
    if (start != null && start == prev && start >= lo && start <= hi) {
      final c = cells[start];
      _arc(canvas, numX(c) + 1 * scale, numX(c) + 18 * scale, yOf([c]), up, line);
    } else if (start != null) {
      draw(start, prev!);
    }
  }

  void _paintTriplets(Canvas canvas, SongRow r, double top, Paint line, PageColors k) {
    final here = {for (final c in r.cells) c.index: c};
    for (final MapEntry(key: a, value: b) in tripletGroups(song.events).entries) {
      final ca = here[a], cb = here[b];
      if (ca == null || cb == null) continue;
      final y = top - (song.parnumation ? 29 : 14) * scale;
      final t = text('3', 11 * scale, k.ink, weight: FontWeight.w600);
      final mid = (ca.x + cb.x + cb.w) / 2;
      final x1 = ca.x, x2 = cb.x + cb.w, gap = t.width / 2 + 3 * scale;
      canvas.drawPath(
          Path()
            ..moveTo(x1, y + 4 * scale)
            ..lineTo(x1, y)
            ..lineTo(mid - gap, y)
            ..moveTo(mid + gap, y)
            ..lineTo(x2, y)
            ..lineTo(x2, y + 4 * scale),
          line);
      t.paint(canvas, Offset(mid - t.width / 2, y - t.height / 2));
    }
  }

  void _paintBar(Canvas canvas, Bar b, double x, double top, double base, PageColors k) {
    final p = Paint()..color = k.ink;
    final y1 = top - 4 * scale, y2 = base + 4 * scale;
    void bar(double at, double w) => canvas.drawRect(Rect.fromLTRB(x + at * scale, y1, x + (at + w) * scale, y2), p);
    void dots(double at) {
      for (final f in const [0.32, 0.68]) {
        canvas.drawCircle(Offset(x + at * scale, y1 + (y2 - y1) * f), 1.8 * scale, p);
      }
    }

    switch (b) {
      case Bar.single:
        bar(0, 1.5);
      case Bar.double:
        bar(0, 1.5);
        bar(4.5, 1.5);
      case Bar.end:
        bar(0, 1.5);
        bar(4, 4);
      case Bar.open:
        bar(0, 4);
        bar(6, 1.5);
        dots(12);
      case Bar.close:
        dots(2);
        bar(6.5, 1.5);
        bar(10, 4);
    }
  }

  void _paintLyrics(Canvas canvas, SongRow r, PageColors k) {
    for (var line = 0; line < r.verses.length; line++) {
      final v = r.verses[line];
      final y = r.top + r.lyricTop + line * lyricSize * 1.4;
      Cell? before;
      var hyphen = false;
      var right = 0.0;
      for (final c in r.cells) {
        final s = c.ev.lyrics[v];
        if (s == null || s.isEmpty) continue;
        final goesOn = s.length > 1 && s.endsWith('-');
        final t = text(goesOn ? s.substring(0, s.length - 1) : s, lyricSize, k.ink);
        final x = c.mid - t.width / 2;
        if (before == null && song.verses > 1) text('$v.', lyricSize, k.ink).paint(canvas, Offset(0, y));
        if (hyphen) _dash(canvas, (right + x) / 2, y, k);
        t.paint(canvas, Offset(x, y));
        right = x + t.width;
        hyphen = goesOn;
        before = c;
      }
      if (hyphen) _dash(canvas, math.min(width - 3 * scale, right + 7 * scale), y, k);
    }
  }

  void _dash(Canvas canvas, double x, double y, PageColors k) => canvas.drawLine(
      Offset(x - 2.5 * scale, y + lyricSize * 0.72),
      Offset(x + 2.5 * scale, y + lyricSize * 0.72),
      Paint()
        ..color = k.ink
        ..strokeWidth = 1.3 * scale);
}

String prettyKey(String k) => k.length == 1 ? k : k[0] + (k[1] == '#' ? '♯' : '♭');

/// "Bb7/F#" -> "B♭7/F♯" (only behind note names: "add9", "m7b5" keep their letters).
String prettyChord(String c) =>
    c.replaceAllMapped(RegExp(r'(^|/)([A-G])([#b])'), (m) => '${m[1]}${m[2]}${m[3] == '#' ? '♯' : '♭'}');

// ---------------------------------------------------------------- pictures of the pages (PDF)

const pageW = 595.0, pageH = 842.0; // A4
const _margin = 42.0;

/// The song on white A4 pages, as pictures ([sharp] pixels per point).
Future<List<ui.Image>> songPages(TypedSong song, {double sharp = 3.5}) async {
  final layout = SongLayout(song, pageW - 2 * _margin, scale: 0.85);
  final pages = <List<SongRow>>[[]];
  var used = layout.headerH;
  for (final r in layout.rows) {
    if (r.cells.isEmpty) continue;
    if (used + r.height > pageH - 2 * _margin && pages.last.isNotEmpty) {
      pages.add([]);
      used = 0;
    }
    pages.last.add(r);
    used += r.height;
  }
  final out = <ui.Image>[];
  for (var p = 0; p < pages.length; p++) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(sharp);
    c.drawRect(const Rect.fromLTWH(0, 0, pageW, pageH), Paint()..color = const Color(0xFFFFFFFF));
    c.translate(_margin, _margin);
    if (p == 0) layout.paintHeader(c, PageColors.paper);
    if (pages[p].isNotEmpty && p > 0) c.translate(0, -pages[p].first.top);
    for (final r in pages[p]) {
      layout.paintRow(c, r, PageColors.paper);
    }
    final pic = rec.endRecording();
    out.add(await pic.toImage((pageW * sharp).round(), (pageH * sharp).round()));
    pic.dispose();
  }
  return out;
}
