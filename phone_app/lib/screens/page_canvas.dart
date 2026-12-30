// One PDF page drawn the viewer's way: rotated / cropped, light / dark / sepia, with its
// drawings (the sheet's own ink underneath, the list's ink on top) and its jump buttons.
// Used by the list viewer (practice + performance mode) and the performance editor.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../page_reader.dart' show toShown;
import '../readings.dart';
import '../registrations.dart';
import '../setlists.dart';

const pens = [0xFF000000, 0xFFD32F2F, 0xFF1565C0];
const highlight = 0x66FFEB3B;
const penWidths = [0.002, 0.0035, 0.006]; // fraction of the page width: thin / medium / thick
const readingScales = [0.5, 0.65, 0.85]; // reading height / character height
const textSizes = [0.018, 0.026, 0.038]; // typed text, fraction of the page width
const highlightWidths = [0.014, 0.025, 0.04];
const jumpColor = Color(0xFFE91E63); // pink
const regColor = Color(0xFF1E88E5); // blue

Color pageBackground(String mode) => switch (mode) {
      'dark' => Colors.black,
      'sepia' => const Color(0xFFF4ECD8),
      _ => Colors.white,
    };

ColorFilter? pageFilter(String mode) {
  switch (mode) {
    case 'dark': // invert: white paper -> black, black notes -> white
      return const ColorFilter.matrix([
        -1, 0, 0, 0, 255, //
        0, -1, 0, 0, 255, //
        0, 0, -1, 0, 255, //
        0, 0, 0, 1, 0,
      ]);
    case 'sepia': // grey level mapped from dark brown (ink) to cream (paper)
      const dark = [91.0, 70.0, 54.0], light = [244.0, 236.0, 216.0];
      return ColorFilter.matrix([
        for (var c = 0; c < 3; c++) ...[
          (light[c] - dark[c]) / 255 * 0.299,
          (light[c] - dark[c]) / 255 * 0.587,
          (light[c] - dark[c]) / 255 * 0.114,
          0,
          dark[c],
        ],
        0, 0, 0, 1, 0,
      ]);
    default:
      return null;
  }
}

/// A box on a page (jump button or registration mark): fractions of the unrotated page.
abstract class PageMark {
  Rect get box;
  set box(Rect r);
  String get label;
  Color get color;
  double? get font => null; // label size as a fraction of the page width (null: fit the box)
}

/// A jump button as shown on a page.
class JumpMark extends PageMark {
  final Jump jump;
  final bool everyList; // stored with the sheet (sheet_marks.json), not in this list
  @override
  final String label; // e.g. "→ p.3" or "→ 4. Gloria p.1"
  JumpMark(this.jump, this.everyList, this.label);
  @override
  Rect get box => jump.box;
  @override
  set box(Rect r) => jump.box = r;
  @override
  Color get color => jumpColor;
}

/// A registration mark as shown on a page: its number / label in the chosen font size.
class RegMarkView extends PageMark {
  final RegMark mark;
  @override
  final String label;
  RegMarkView(this.mark, this.label);
  @override
  Rect get box => mark.box;
  @override
  set box(Rect r) => mark.box = r;
  @override
  Color get color => regColor;
  @override
  double? get font => mark.font;
}

/// A reading as shown now: pinyin or zhuyin.
String readingText(String pinyin) => readingStyle.value == 'zhuyin' ? toZhuyin(pinyin) : pinyin;

/// The words of a label laid out for a page [pageWidth] px wide.
TextPainter layLabel(Stroke s, double pageWidth, Paint paint) => TextPainter(
      text: TextSpan(
          text: s.text ?? readingText(s.reading!),
          style: TextStyle(
              foreground: paint, fontSize: s.width * pageWidth, height: s.text == null ? 1 : 1.15, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout();

/// Long readings (zhuāng) are squeezed so they don't run into the next character's.
double _squeeze(Stroke s, double textWidth, double pageWidth) {
  final room = s.width * pageWidth * 2.4;
  return s.text == null && textWidth > room ? room / textWidth : 1;
}

/// The label at [at] (fractions of the page), the nearest one if several; [size] = the page on
/// screen, [margin] = how far beside it (px) still counts.
Stroke? labelAt(Iterable<Stroke> strokes, Offset at, Size size, {double margin = 2}) {
  Stroke? best;
  var bestD = double.infinity;
  for (final s in strokes) {
    if (!s.isLabel) continue;
    final a = toShown(at, s.turns), b = toShown(s.points.first, s.turns);
    final shown = s.turns.isOdd ? size.flipped : size;
    final d = Offset((a.dx - b.dx) * shown.width, (a.dy - b.dy) * shown.height);
    final t = layLabel(s, size.width, Paint());
    final hw = t.width * _squeeze(s, t.width, size.width) / 2, hh = t.height / 2;
    t.dispose();
    if (d.dx.abs() > hw + margin || d.dy.abs() > hh + margin || d.distance >= bestD) continue;
    best = s;
    bestD = d.distance;
  }
  return best;
}

/// One PDF page fitted to the available space, with its ink on top and (in draw mode)
/// a pointer layer that records strokes.
class PageCanvas extends StatefulWidget {
  final PdfDocument doc;
  final int pageNumber;
  final double aspect; // unrotated page width / height
  final int turns;
  final Rect crop;
  final String mode;
  final List<Stroke> under; // the sheet's own drawings
  final List<Stroke> strokes; // this list's drawings (new strokes go here)
  final bool drawing;
  final String tool;
  final int penColor;
  final int thickness;
  final int renderScale;
  final void Function(Stroke) onStroke;
  final void Function(Stroke) onErase; // a stroke of [under] or [strokes]
  final void Function(Offset at, Size size)? onLabelTap; // reading / text tool: a touch (fractions), page size
  final void Function(Stroke s, Offset from)? onLabelMoved; // a reading / text was dragged
  final List<PageMark> marks; // jump buttons + registration marks
  final bool marksMovable; // practice mode: drag a box to move it, its corner to resize it
  final void Function(PageMark)? onMarkDown; // a finger came down on a box
  final VoidCallback? onMarkMoved; // a box was moved / resized (finger lifted)
  const PageCanvas({
    super.key,
    required this.doc,
    required this.pageNumber,
    required this.aspect,
    required this.turns,
    required this.crop,
    required this.mode,
    this.under = const [],
    required this.strokes,
    this.drawing = false,
    this.tool = 'pen',
    this.penColor = 0xFF000000,
    this.thickness = 1,
    this.renderScale = 1,
    required this.onStroke,
    required this.onErase,
    this.onLabelTap,
    this.onLabelMoved,
    this.marks = const [],
    this.marksMovable = false,
    this.onMarkDown,
    this.onMarkMoved,
  });

  @override
  State<PageCanvas> createState() => _PageCanvasState();
}

class _PageCanvasState extends State<PageCanvas> {
  int? _pointer;
  final _active = <int>{};
  bool _blocked = false; // a second finger came down: no drawing until all fingers are up
  List<Offset>? _current;
  Offset? _tapAt; // reading / text tool: where the finger came down
  Stroke? _label; // ...and the reading / text under it, being moved once the finger travels
  Offset _labelFrom = Offset.zero;
  bool _labelMoving = false;
  bool get _labelTool => widget.tool == 'reading' || widget.tool == 'text';
  Size _size = Size.zero;

  // jump box being moved / resized
  int? _jumpPointer;
  bool _jumpResize = false, _jumpMoved = false;
  Offset _jumpTravel = Offset.zero; // a box only starts moving after a few pixels (a tap jumps)

  Offset _norm(Offset local) =>
      Offset((local.dx / _size.width).clamp(0.0, 1.0), (local.dy / _size.height).clamp(0.0, 1.0));

  void _eraseAt(Offset local) {
    const radius = 18.0; // px
    for (final s in [...widget.strokes, ...widget.under]) {
      if (s.isLabel) {
        if (labelAt([s], _norm(local), _size) != null) widget.onErase(s);
        continue;
      }
      final hit = s.points.any((p) =>
          (Offset(p.dx * _size.width, p.dy * _size.height) - local).distance <
          radius + s.width * _size.width / 2);
      if (hit) widget.onErase(s);
    }
  }

  void _down(PointerDownEvent e) {
    _active.add(e.pointer);
    if (_active.length > 1) {
      // two fingers = zoom / move, not drawing
      _blocked = true;
      _pointer = null;
      _tapAt = null;
      if (_labelMoving) setState(() => _label!.points[0] = _labelFrom);
      _label = null;
      _labelMoving = false;
      if (_current != null) setState(() => _current = null);
      return;
    }
    if (_blocked) return;
    _pointer = e.pointer;
    if (_labelTool) {
      _tapAt = e.localPosition;
      _label = labelAt([...widget.strokes, ...widget.under], _norm(e.localPosition), _size, margin: 14);
      _labelFrom = _label?.points.first ?? Offset.zero;
      _labelMoving = false;
    } else if (widget.tool == 'eraser') {
      _eraseAt(e.localPosition);
    } else {
      setState(() => _current = [_norm(e.localPosition)]);
    }
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if (_labelTool) {
      final s = _label, start = _tapAt;
      if (s == null || start == null) return;
      final d = e.localPosition - start;
      if (!_labelMoving && d.distance < 8) return;
      _labelMoving = true;
      setState(() => s.points[0] = Offset((_labelFrom.dx + d.dx / _size.width).clamp(0.0, 1.0),
          (_labelFrom.dy + d.dy / _size.height).clamp(0.0, 1.0)));
      return;
    }
    if (widget.tool == 'eraser') {
      _eraseAt(e.localPosition);
      return;
    }
    final cur = _current;
    if (cur == null) return;
    final p = _norm(e.localPosition);
    if ((p - cur.last).distance < 0.0015) return;
    setState(() => cur.add(p));
  }

  void _up(PointerEvent e) {
    _active.remove(e.pointer);
    if (_active.isEmpty) _blocked = false;
    if (e.pointer != _pointer) return;
    _pointer = null;
    final tap = _tapAt;
    _tapAt = null;
    final label = _label;
    _label = null;
    if (_labelMoving) {
      _labelMoving = false;
      widget.onLabelMoved?.call(label!, _labelFrom);
      return;
    }
    if (tap != null && e is PointerUpEvent && (e.localPosition - tap).distance < 20) {
      widget.onLabelTap?.call(_norm(tap), _size);
    }
    final cur = _current;
    _current = null;
    if (cur == null || _labelTool || widget.tool == 'eraser') return;
    if (cur.length == 1) cur.add(cur.first + const Offset(0.0005, 0.0005)); // a dot
    final hl = widget.tool == 'highlight';
    final width = (hl ? highlightWidths : penWidths)[widget.thickness];
    widget.onStroke(Stroke(hl ? highlight : widget.penColor, width, hl, cur));
  }

  // ---------------------------------------------------------------- jump boxes

  Widget _markBox(PageMark m, double uw, double uh) {
    final b = m.box;
    final color = m.color;
    const handle = 26.0;
    return Positioned(
      left: b.left * uw,
      top: b.top * uh,
      width: b.width * uw,
      height: b.height * uh,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          widget.onMarkDown?.call(m);
          if (!widget.marksMovable || _jumpPointer != null) return;
          _jumpPointer = e.pointer;
          _jumpMoved = false;
          _jumpTravel = Offset.zero;
          // bottom-right corner: resize; anywhere else: move
          _jumpResize = e.localPosition.dx > b.width * uw - handle && e.localPosition.dy > b.height * uh - handle;
        },
        onPointerMove: (e) {
          if (e.pointer != _jumpPointer || _active.length > 1) return;
          if (!_jumpMoved) {
            _jumpTravel += e.localDelta;
            if (_jumpTravel.distance < 8) return;
          }
          final step = _jumpMoved ? e.localDelta : _jumpTravel;
          final d = Offset(step.dx / uw, step.dy / uh);
          if (d == Offset.zero) return;
          _jumpMoved = true;
          final r = m.box;
          setState(() {
            if (_jumpResize) {
              m.box = Rect.fromLTRB(r.left, r.top, (r.right + d.dx).clamp(r.left + 0.04, 1.0),
                  (r.bottom + d.dy).clamp(r.top + 0.025, 1.0));
            } else {
              final dx = d.dx.clamp(-r.left, 1 - r.right), dy = d.dy.clamp(-r.top, 1 - r.bottom);
              m.box = r.shift(Offset(dx, dy));
            }
          });
        },
        onPointerUp: (e) => _jumpUp(e),
        onPointerCancel: (e) => _jumpUp(e),
        child: Container(
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            border: Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Stack(children: [
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Text(m.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: color.withValues(alpha: 0.9),
                          fontWeight: FontWeight.bold,
                          fontSize: m.font == null ? null : m.font! * uw,
                          height: 1.1)),
                ),
              ),
            ),
            if (widget.marksMovable)
              Positioned(
                right: 1,
                bottom: 1,
                child: Icon(Icons.open_in_full, size: 14, color: color.withValues(alpha: 0.7)),
              ),
          ]),
        ),
      ),
    );
  }

  void _jumpUp(PointerEvent e) {
    if (e.pointer != _jumpPointer) return;
    _jumpPointer = null;
    if (_jumpMoved) widget.onMarkMoved?.call();
  }

  @override
  Widget build(BuildContext context) {
    final filter = pageFilter(widget.mode);
    final turns = widget.turns, crop = widget.crop;
    final shownAspect = (turns.isOdd ? 1 / widget.aspect : widget.aspect) * crop.width / crop.height;
    return LayoutBuilder(builder: (c, box) {
      // w x h: the shown (rotated, cropped) part on screen
      var w = box.maxWidth, h = w / shownAspect;
      if (h > box.maxHeight) {
        h = box.maxHeight;
        w = h * shownAspect;
      }
      // the whole rotated page at that scale, and the whole unrotated page
      final rw = w / crop.width, rh = h / crop.height;
      final uw = turns.isOdd ? rh : rw, uh = turns.isOdd ? rw : rh;
      _size = Size(uw, uh); // ink + pointer coordinates are in the unrotated page
      final k = widget.renderScale.toDouble();
      Widget page = PdfPageView(
        document: widget.doc,
        pageNumber: widget.pageNumber,
        decoration: const BoxDecoration(color: Colors.white),
      );
      if (k > 1) {
        page = FittedBox(fit: BoxFit.fill, child: SizedBox(width: uw * k, height: uh * k, child: page));
      }
      if (filter != null) page = ColorFiltered(colorFilter: filter, child: page);
      final full = SizedBox(
        width: uw,
        height: uh,
        child: Stack(fit: StackFit.expand, children: [
          page,
          IgnorePointer(
            child: CustomPaint(
                painter: _InkPainter(widget.under, widget.strokes, _current, widget, widget.mode == 'dark')),
          ),
          if (!widget.drawing)
            Stack(children: [for (final m in widget.marks) _markBox(m, uw, uh)]),
          if (widget.drawing)
            Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _down,
              onPointerMove: _move,
              onPointerUp: _up,
              onPointerCancel: _up,
              child: const SizedBox.expand(),
            ),
        ]),
      );
      return Center(
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(clipBehavior: Clip.hardEdge, children: [
            Positioned(
              left: -crop.left * rw,
              top: -crop.top * rh,
              width: rw,
              height: rh,
              child: RotatedBox(quarterTurns: turns, child: full),
            ),
          ]),
        ),
      );
    });
  }
}

class _InkPainter extends CustomPainter {
  final List<Stroke> under;
  final List<Stroke> strokes;
  final List<Offset>? current;
  final PageCanvas w;
  final bool dark;
  _InkPainter(this.under, this.strokes, this.current, this.w, this.dark);

  void _draw(Canvas canvas, Size size, List<Offset> pts, int color, double width) {
    // black ink would vanish on the inverted (dark) page: draw it white there
    final c = dark && color == 0xFF000000 ? 0xFFFFFFFF : color;
    final paint = Paint()
      ..color = Color(c)
      ..strokeWidth = width * size.width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final path = Path()..moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx * size.width, p.dy * size.height);
    }
    canvas.drawPath(path, paint);
  }

  void _drawReading(Canvas canvas, Size size, Stroke s) {
    final font = s.width * size.width;
    TextPainter lay(Paint paint) => layLabel(s, size.width, paint);
    final text = lay(Paint()..color = Color(dark && s.color == 0xFF000000 ? 0xFFFFFFFF : s.color));
    // a paper-coloured edge keeps it readable over notes and the row above
    final edge = lay(Paint()
      ..color = pageBackground(w.mode).withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = font * 0.18);
    canvas.save();
    canvas.translate(s.points.first.dx * size.width, s.points.first.dy * size.height);
    canvas.rotate(-s.turns * math.pi / 2);
    canvas.scale(_squeeze(s, text.width, size.width), 1);
    final at = Offset(-text.width / 2, -text.height / 2);
    edge.paint(canvas, at);
    text.paint(canvas, at);
    canvas.restore();
    edge.dispose();
    text.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in [...under, ...strokes]) {
      if (s.isLabel) {
        _drawReading(canvas, size, s);
        continue;
      }
      if (s.points.isNotEmpty) _draw(canvas, size, s.points, s.color, s.width);
    }
    final cur = current;
    if (cur != null && cur.isNotEmpty) {
      final hl = w.tool == 'highlight';
      _draw(canvas, size, cur, hl ? highlight : w.penColor, (hl ? highlightWidths : penWidths)[w.thickness]);
    }
  }

  @override
  bool shouldRepaint(covariant _InkPainter old) => true;
}
