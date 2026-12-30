// The keyboards of the Type tab: notes and chords. (Lyrics use the Android keyboard.)
// A number key: tap = middle, slide up = dot above (high), slide down = dot below (low).
import 'package:material_ui/material_ui.dart';

import '../typed_editor.dart';
import '../typed_page.dart' show pageFont, prettyChord;
import '../typed_song.dart';

const _keyH = 54.0;

class KeyCap extends StatelessWidget {
  final Widget child;
  final String tip;
  final VoidCallback? onTap;
  final bool on; // switched on
  final bool strong;
  final double height;
  const KeyCap(
      {super.key,
      required this.child,
      required this.tip,
      required this.onTap,
      this.on = false,
      this.strong = false,
      this.height = _keyH});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = on
        ? cs.primary
        : strong
            ? cs.surfaceContainerLowest
            : cs.surfaceContainerHigh;
    final fg = on ? cs.onPrimary : cs.onSurface;
    return Semantics(
      button: true,
      label: tip,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(2.5),
        child: Material(
          color: bg,
          elevation: strong ? 1 : 0,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: SizedBox(
              height: height,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: onTap == null ? fg.withValues(alpha: 0.35) : fg, fontSize: 18),
                    child: IconTheme.merge(
                        data: IconThemeData(color: onTap == null ? fg.withValues(alpha: 0.35) : fg, size: 22), child: child),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small text under a big sign.
class _Labeled extends StatelessWidget {
  final Widget sign;
  final String label;
  const _Labeled(this.sign, this.label);

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(height: 28, child: Center(child: sign)),
        Text(label, style: const TextStyle(fontSize: 11, height: 1.2)),
      ]);
}

/// A key that also listens to sliding up and down.
class DigitKey extends StatefulWidget {
  final int degree;
  final void Function(int octave) onKey;
  const DigitKey(this.degree, this.onKey, {super.key});

  @override
  State<DigitKey> createState() => _DigitKeyState();
}

class _DigitKeyState extends State<DigitKey> {
  double _dy = 0;
  int? _octave; // while the finger is down

  int _of(double dy) => dy < -14 ? 1 : dy > 14 ? -1 : 0;

  void _end({bool cancel = false}) {
    final o = _octave;
    setState(() => _octave = null);
    if (o != null && !cancel) widget.onKey(o);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final down = _octave != null;
    final fg = down ? cs.onPrimary : cs.onSurface;
    Widget dot(int o) => Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
              shape: BoxShape.circle, color: _octave == o ? fg : fg.withValues(alpha: down ? 0 : 0.22)),
        );
    return Semantics(
      button: true,
      label: 'note ${widget.degree}',
      onTap: () => widget.onKey(0),
      excludeSemantics: true,
      child: Listener(
        // raw touches: quick typing with two thumbs must not lose or delay a key
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => setState(() {
          _dy = 0;
          _octave = 0;
        }),
        onPointerMove: (e) {
          _dy += e.delta.dy;
          if (_octave != null && _of(_dy) != _octave) setState(() => _octave = _of(_dy));
        },
        onPointerUp: (_) => _end(),
        onPointerCancel: (_) => _end(cancel: true),
        child: Padding(
          padding: const EdgeInsets.all(2.5),
          child: Material(
            color: down ? cs.primary : cs.surfaceContainerLowest,
            elevation: 1,
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: _keyH + 14,
              child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                dot(1),
                Text('${widget.degree}',
                    style: TextStyle(fontSize: 26, height: 1, fontWeight: FontWeight.w500, color: fg)),
                dot(-1),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A "1" with its lines and dots, as the note will look.
class _Sign extends StatelessWidget {
  final int lines, octave;
  final bool above; // lines above the number (Parnumation)
  const _Sign({this.lines = 0, this.octave = 0, this.above = false});

  @override
  Widget build(BuildContext context) {
    final color = DefaultTextStyle.of(context).style.color ?? const Color(0xFF000000);
    return CustomPaint(size: const Size(20, 28), painter: _SignPainter(lines, octave, above, color));
  }
}

class _SignPainter extends CustomPainter {
  final int lines, octave;
  final bool above;
  final Color color;
  _SignPainter(this.lines, this.octave, this.above, this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final t = TextPainter(
        text: TextSpan(text: '1', style: TextStyle(fontSize: 18, color: color, fontWeight: FontWeight.w500, height: 1, fontFamily: pageFont)),
        textDirection: TextDirection.ltr)
      ..layout();
    final mid = s.height / 2 + (lines == 0 ? 0 : above ? 3 : -3);
    t.paint(canvas, Offset((s.width - t.width) / 2, mid - 9));
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6;
    for (var i = 0; i < lines; i++) {
      final y = above ? mid - 10 - 3.5 * i : mid + 9 + 3.5 * i;
      canvas.drawLine(Offset(3, y), Offset(s.width - 3, y), p);
    }
    if (octave != 0) canvas.drawCircle(Offset(s.width / 2, mid - 12.0 * octave), 2.2, p);
  }

  @override
  bool shouldRepaint(_SignPainter o) =>
      o.lines != lines || o.octave != octave || o.above != above || o.color != color;
}

class NoteKeyboard extends StatelessWidget {
  final SongEditor ed;
  final VoidCallback changed;
  final VoidCallback onText;
  const NoteKeyboard({super.key, required this.ed, required this.changed, required this.onText});

  @override
  Widget build(BuildContext context) {
    void Function() act(void Function() f) => () {
          f();
          changed();
        };
    final parn = ed.song.parnumation;
    final target = ed.target;
    final note = target == null ? null : ed.events[target];
    final canHold = ed.events.take(ed.cursor).any((e) => e.timed);
    Widget k(Widget child, String tip, void Function()? f, {bool on = false, int flex = 1}) =>
        Expanded(flex: flex, child: KeyCap(tip: tip, on: on, onTap: f == null ? null : act(f), child: child));

    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        for (final (l, name) in const [(0, '1 beat'), (1, '½'), (2, '¼'), (3, '⅛')])
          k(_Labeled(_Sign(lines: l, above: parn), name), 'length $name', () => ed.setLevel(l), on: ed.shownLevel == l),
        k(const _Labeled(Text('3', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)), 'triplet'), 'triplet',
            ed.toggleTriplet,
            on: ed.shownTriplet),
        k(const _Labeled(_ArcSign(), 'slur'), 'slur to the next note', target == null ? null : ed.toggleJoin,
            on: note?.join ?? false),
        k(const Text('♯', style: TextStyle(fontSize: 22)), 'sharp', target == null ? null : () => ed.alter(1),
            on: (note?.alter ?? 0) > 0),
        k(const Text('♭', style: TextStyle(fontSize: 22)), 'flat', target == null ? null : () => ed.alter(-1),
            on: (note?.alter ?? 0) < 0),
      ]),
      Row(children: [
        for (var d = 1; d <= 7; d++) Expanded(child: DigitKey(d, (o) => act(() => ed.digit(d, octave: o))())),
        Expanded(
            child: KeyCap(
                tip: 'rest',
                strong: true,
                height: _keyH + 14,
                onTap: act(() => ed.digit(0)),
                child: const _Labeled(Text('0', style: TextStyle(fontSize: 26, height: 1)), 'rest'))),
      ]),
      Row(children: [
        k(_Labeled(Text(parn ? '.' : '–', style: const TextStyle(fontSize: 24, height: 1, fontWeight: FontWeight.w700)), 'longer'),
            'hold the note longer', canHold ? () => ed.hold(parn ? null : 0) : null,
            flex: 4),
        k(const _Labeled(Text('1·', style: TextStyle(fontSize: 20)), 'dotted'), 'dotted', canHold ? ed.dotted : null, flex: 4),
        k(const _Sign(octave: 1), 'octave higher', target == null ? null : () => ed.shiftOctave(1), flex: 4),
        k(const _Sign(octave: -1), 'octave lower', target == null ? null : () => ed.shiftOctave(-1), flex: 4),
        for (final (b, name) in const [
          (Bar.single, 'bar line'),
          (Bar.double, 'double bar'),
          (Bar.open, 'repeat from here'),
          (Bar.close, 'repeat to here'),
          (Bar.end, 'end of the song'),
        ])
          k(_BarSign(b), name, () => ed.bar(b), flex: b == Bar.single ? 5 : 3),
      ]),
      Row(children: [
        Expanded(flex: 3, child: KeyCap(tip: 'text such as Reff:', onTap: onText, child: const Text('Reff: / text', style: TextStyle(fontSize: 14)))),
        k(const Text('↵ new line', style: TextStyle(fontSize: 14)), 'new line', ed.newLine, flex: 3),
        k(const Icon(Icons.arrow_back), 'left', () => ed.move(-1), flex: 3),
        k(const Icon(Icons.arrow_forward), 'right', () => ed.move(1), flex: 3),
        k(const Icon(Icons.backspace_outlined), 'delete', ed.backspace, flex: 4),
      ]),
    ]);
  }
}

class _ArcSign extends StatelessWidget {
  const _ArcSign();
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(28, 12), painter: _ArcPainter(DefaultTextStyle.of(context).style.color!));
}

class _ArcPainter extends CustomPainter {
  final Color color;
  _ArcPainter(this.color);
  @override
  void paint(Canvas canvas, Size s) => canvas.drawPath(
      Path()
        ..moveTo(1, s.height - 1)
        ..cubicTo(6, 0, s.width - 6, 0, s.width - 1, s.height - 1),
      Paint()
        ..color = color
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke);
  @override
  bool shouldRepaint(_ArcPainter o) => o.color != color;
}

class _BarSign extends StatelessWidget {
  final Bar bar;
  const _BarSign(this.bar);
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(20, 26), painter: _BarPainter(bar, DefaultTextStyle.of(context).style.color!));
}

class _BarPainter extends CustomPainter {
  final Bar bar;
  final Color color;
  _BarPainter(this.bar, this.color);
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = color;
    void line(double x, double w) => canvas.drawRect(Rect.fromLTWH(x, 0, w, s.height), p);
    void dots(double x) {
      canvas.drawCircle(Offset(x, s.height * .33), 2, p);
      canvas.drawCircle(Offset(x, s.height * .67), 2, p);
    }

    switch (bar) {
      case Bar.single:
        line(9, 2);
      case Bar.double:
        line(6, 2);
        line(12, 2);
      case Bar.end:
        line(5, 2);
        line(10, 5);
      case Bar.open:
        line(2, 5);
        line(10, 2);
        dots(17);
      case Bar.close:
        dots(3);
        line(8, 2);
        line(13, 5);
    }
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.bar != bar || o.color != color;
}

// ---------------------------------------------------------------- chords

/// Chord keys: build a chord part by part on the marked note, or tap one that was used before.
class ChordKeyboard extends StatelessWidget {
  final SongEditor ed;
  final VoidCallback changed;
  const ChordKeyboard({super.key, required this.ed, required this.changed});

  static const _kinds = ['m', '7', 'm7', 'maj7', 'sus4', 'sus2', 'dim', 'aug', '6', '9', 'add9', 'm7b5'];

  @override
  Widget build(BuildContext context) {
    final m = ed.marked;
    final at = m != null && m < ed.events.length && ed.events[m].timed;
    final chord = at ? ed.events[m].chord : '';
    final slash = chord.indexOf('/');
    final main = slash < 0 ? chord : chord.substring(0, slash);
    final bass = slash < 0 ? null : chord.substring(slash + 1);
    final rootLen = main.length > 1 && (main[1] == '#' || main[1] == 'b') ? 2 : 1;
    final root = main.isEmpty ? '' : main.substring(0, rootLen);
    final kind = main.isEmpty ? '' : main.substring(rootLen);

    void put(String c) {
      ed.setChord(c);
      changed();
    }

    String join(String r, String k, String? b) => '$r$k${b == null ? '' : '/$b'}';
    void letter(String l) => put(bass != null ? join(root, kind, l) : join(l, kind, null));
    void accidental(String a) {
      String flip(String n) => n.length > 1 && n[1] == a ? n[0] : n[0] + a;
      if (bass != null && bass.isNotEmpty) return put(join(root, kind, flip(bass)));
      put(join(flip(root), kind, bass));
    }

    final quick = <String>[
      ...ed.usedChords,
      for (final c in chordsOfKey(ed.song.key))
        if (!ed.usedChords.contains(c)) c,
    ];
    Widget k(Widget child, String tip, VoidCallback? f, {bool on = false, bool strong = false, int flex = 1}) =>
        Expanded(flex: flex, child: KeyCap(tip: tip, on: on, strong: strong, onTap: f, child: child));

    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 4), children: [
          for (final c in quick)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: ActionChip(
                label: Text(prettyChord(c), style: const TextStyle(fontWeight: FontWeight.w600)),
                onPressed: at ? () => put(c) : null,
              ),
            ),
        ]),
      ),
      Row(children: [
        for (final l in const ['C', 'D', 'E', 'F', 'G', 'A', 'B'])
          k(Text(l, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)), 'chord $l', at ? () => letter(l) : null,
              strong: true, on: (bass ?? root).startsWith(l)),
        k(const Text('♯', style: TextStyle(fontSize: 22)), 'sharp', root.isEmpty ? null : () => accidental('#')),
        k(const Text('♭', style: TextStyle(fontSize: 22)), 'flat', root.isEmpty ? null : () => accidental('b')),
      ]),
      for (final part in [_kinds.sublist(0, 6), _kinds.sublist(6)])
        Row(children: [
          for (final q in part)
            k(Text(q.replaceAll('b5', '♭5')), 'chord $q',
                root.isEmpty ? null : () => put(join(root, kind == q ? '' : q, bass)),
                on: kind == q),
        ]),
      Row(children: [
        k(const Text('/ bass', style: TextStyle(fontSize: 15)), 'bass note',
            root.isEmpty ? null : () => put(join(root, kind, bass == null ? '' : null)),
            on: bass != null, flex: 3),
        k(const Text('No chord', style: TextStyle(fontSize: 14)), 'remove the chord', chord.isEmpty ? null : () => put(''), flex: 3),
        k(const Icon(Icons.arrow_back), 'note before', () {
          ed.markTimed(-1);
          changed();
        }, flex: 3),
        k(const Icon(Icons.arrow_forward), 'next note', () {
          ed.markTimed(1);
          changed();
        }, flex: 4),
      ]),
    ]);
  }
}
