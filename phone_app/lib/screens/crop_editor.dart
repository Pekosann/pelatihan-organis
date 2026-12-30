// Rotate / crop one page. Used by the list viewer (PDF pages, saved as a layout, the PDF is
// unchanged) and by the Scan tab (the scanned picture itself is rotated and cropped).
//   ↺ ↻          turn the page a quarter turn (the crop turns with it)
//   drag corners / edges to crop, drag inside the frame to move it
//   Left / Right / Top / Bottom half: quick crops for booklets and two songs on one page
import 'package:material_ui/material_ui.dart';

import '../page_layout.dart';

class CropResult {
  final int turns;
  final Rect crop;
  const CropResult(this.turns, this.crop);
}

Future<CropResult?> showCropEditor(
  BuildContext context, {
  required Widget page,
  required double aspect,
  int turns = 0,
  Rect crop = SheetPage.full,
  String title = 'Rotate / crop',
}) =>
    Navigator.of(context).push<CropResult>(MaterialPageRoute(
      builder: (_) => _CropEditor(page: page, aspect: aspect, turns: turns, crop: crop, title: title),
    ));

class _CropEditor extends StatefulWidget {
  final Widget page;
  final double aspect;
  final int turns;
  final Rect crop;
  final String title;
  const _CropEditor(
      {required this.page, required this.aspect, required this.turns, required this.crop, required this.title});

  @override
  State<_CropEditor> createState() => _CropEditorState();
}

enum _Grip { tl, t, tr, r, br, b, bl, l, move }

class _CropEditorState extends State<_CropEditor> {
  late int _turns = widget.turns % 4;
  late Rect _crop = widget.crop;
  Rect _box = Rect.zero; // the rotated page on screen
  _Grip? _grip;
  Offset _last = Offset.zero;

  static const _minSize = 0.08;

  void _rotate(int delta) => setState(() {
        _turns = (_turns + delta) % 4;
        _crop = rotateCrop(_crop, delta % 4);
      });

  Offset _toScreen(Offset f) => Offset(_box.left + f.dx * _box.width, _box.top + f.dy * _box.height);

  _Grip? _hit(Offset p) {
    final r = Rect.fromPoints(_toScreen(_crop.topLeft), _toScreen(_crop.bottomRight));
    const corner = 36.0, edge = 26.0;
    final corners = {
      _Grip.tl: r.topLeft,
      _Grip.tr: r.topRight,
      _Grip.br: r.bottomRight,
      _Grip.bl: r.bottomLeft,
    };
    for (final e in corners.entries) {
      if ((e.value - p).distance < corner) return e.key;
    }
    final inX = p.dx > r.left && p.dx < r.right, inY = p.dy > r.top && p.dy < r.bottom;
    if (inX && (p.dy - r.top).abs() < edge) return _Grip.t;
    if (inX && (p.dy - r.bottom).abs() < edge) return _Grip.b;
    if (inY && (p.dx - r.left).abs() < edge) return _Grip.l;
    if (inY && (p.dx - r.right).abs() < edge) return _Grip.r;
    if (r.contains(p)) return _Grip.move;
    return null;
  }

  void _drag(Offset delta) {
    final dx = delta.dx / _box.width, dy = delta.dy / _box.height;
    var l = _crop.left, t = _crop.top, r = _crop.right, b = _crop.bottom;
    switch (_grip) {
      case _Grip.move:
        final mx = dx.clamp(-l, 1 - r), my = dy.clamp(-t, 1 - b);
        l += mx;
        r += mx;
        t += my;
        b += my;
      case _Grip.tl:
        l += dx;
        t += dy;
      case _Grip.t:
        t += dy;
      case _Grip.tr:
        r += dx;
        t += dy;
      case _Grip.r:
        r += dx;
      case _Grip.br:
        r += dx;
        b += dy;
      case _Grip.b:
        b += dy;
      case _Grip.bl:
        l += dx;
        b += dy;
      case _Grip.l:
        l += dx;
      case null:
        return;
    }
    l = l.clamp(0.0, r - _minSize);
    t = t.clamp(0.0, b - _minSize);
    r = r.clamp(l + _minSize, 1.0);
    b = b.clamp(t + _minSize, 1.0);
    setState(() => _crop = Rect.fromLTRB(l, t, r, b));
  }

  @override
  Widget build(BuildContext context) {
    final rotatedAspect = _turns.isOdd ? 1 / widget.aspect : widget.aspect;
    Widget preset(String label, Rect r) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: ActionChip(label: Text(label), onPressed: () => setState(() => _crop = r)),
        );
    return Scaffold(
      backgroundColor: const Color(0xFF303030),
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              _turns = 0;
              _crop = SheetPage.full;
            }),
            child: const Text('Reset'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: () => Navigator.pop(context, CropResult(_turns, _crop)),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (c, box) {
              const pad = 28.0;
              final maxW = box.maxWidth - 2 * pad, maxH = box.maxHeight - 2 * pad;
              var w = maxW, h = w / rotatedAspect;
              if (h > maxH) {
                h = maxH;
                w = h * rotatedAspect;
              }
              _box = Rect.fromLTWH((box.maxWidth - w) / 2, (box.maxHeight - h) / 2, w, h);
              final uw = _turns.isOdd ? h : w, uh = _turns.isOdd ? w : h;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (d) {
                  _grip = _hit(d.localPosition);
                  _last = d.localPosition;
                },
                onPanUpdate: (d) {
                  _drag(d.localPosition - _last);
                  _last = d.localPosition;
                },
                onPanEnd: (_) => _grip = null,
                child: Stack(children: [
                  Positioned.fromRect(
                    rect: _box,
                    child: RotatedBox(
                      quarterTurns: _turns,
                      child: SizedBox(width: uw, height: uh, child: widget.page),
                    ),
                  ),
                  Positioned.fill(child: CustomPaint(painter: _FramePainter(_box, _crop))),
                ]),
              );
            }),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(children: [
              IconButton.filledTonal(
                  tooltip: 'Turn left', onPressed: () => _rotate(3), icon: const Icon(Icons.rotate_left)),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                  tooltip: 'Turn right', onPressed: () => _rotate(1), icon: const Icon(Icons.rotate_right)),
              const SizedBox(width: 8),
              preset('Whole', SheetPage.full),
              preset('Left half', const Rect.fromLTRB(0, 0, 0.5, 1)),
              preset('Right half', const Rect.fromLTRB(0.5, 0, 1, 1)),
              preset('Top half', const Rect.fromLTRB(0, 0, 1, 0.5)),
              preset('Bottom half', const Rect.fromLTRB(0, 0.5, 1, 1)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  final Rect box, crop;
  _FramePainter(this.box, this.crop);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(box.left + crop.left * box.width, box.top + crop.top * box.height,
        box.left + crop.right * box.width, box.top + crop.bottom * box.height);
    final shade = Paint()..color = const Color(0x99000000);
    canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(box), Path()..addRect(r)), shade);
    canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white);
    final grip = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = Colors.lightBlueAccent;
    const g = 18.0;
    for (final (p, sx, sy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomRight, -1.0, -1.0),
      (r.bottomLeft, 1.0, -1.0),
    ]) {
      canvas.drawLine(p, p + Offset(g * sx, 0), grip);
      canvas.drawLine(p, p + Offset(0, g * sy), grip);
    }
    for (final p in [r.centerLeft, r.centerRight]) {
      canvas.drawLine(p - const Offset(0, g / 2), p + const Offset(0, g / 2), grip);
    }
    for (final p in [r.topCenter, r.bottomCenter]) {
      canvas.drawLine(p - const Offset(g / 2, 0), p + const Offset(g / 2, 0), grip);
    }
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) => old.box != box || old.crop != crop;
}
