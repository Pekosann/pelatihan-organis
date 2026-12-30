// Typing a song: the page on top, the keyboard (Notes / Chords / Lyrics) below.
//   tap a note      -> marked: length, octave, sharp, triplet, delete work on it; a number replaces it
//   tap beside it   -> the cursor goes there
// Saved by itself, one second after the last change and when leaving.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../typed_editor.dart';
import '../typed_page.dart';
import '../typed_song.dart';
import '../typed_store.dart';
import 'typing_keyboard.dart';

enum TypeMode { notes, chords, lyrics }

class TypeEditorScreen extends StatefulWidget {
  final TypedSong song;
  final File? file;

  /// Share as 'pdf' or 'xml' (kept outside, so that this screen has no Android parts).
  final Future<void> Function(BuildContext context, TypedSong song, String kind)? onShare;
  const TypeEditorScreen({super.key, required this.song, this.file, this.onShare});

  @override
  State<TypeEditorScreen> createState() => TypeEditorScreenState();
}

class TypeEditorScreenState extends State<TypeEditorScreen> with WidgetsBindingObserver {
  late final SongEditor ed = SongEditor(widget.song);
  late File? _file = widget.file;
  TypeMode mode = TypeMode.notes;
  int _verse = 1;
  int _verses = 1; // chips shown (a new verse has no words yet)
  final _lyrics = TextEditingController();
  final _lyricsFocus = FocusNode();
  final _keys = FocusNode();
  final _scroll = ScrollController();
  Timer? _timer;
  bool _dirty = false;
  Future<void> _saving = Future.value();
  bool _lyricsRemembered = false; // one undo step for a stretch of lyrics typing
  SongLayout? _layout;
  int? _lyricNote; // the note of the syllable at the text cursor

  TypedSong get song => ed.song;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _verses = song.verses;
    _lyrics.addListener(_lyricsMoved);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _lyrics.dispose();
    _lyricsFocus.dispose();
    _keys.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) save();
  }

  // -------------------------------------------------------------- saving

  bool get _empty => song.events.isEmpty && song.title.isEmpty && song.spareLyrics.isEmpty;

  Future<void> save() {
    _timer?.cancel();
    return _saving = _saving.then((_) async {
      if (!_dirty || (_file == null && _empty)) return;
      _dirty = false;
      try {
        _file = await saveTyped(song, _file);
      } catch (e) {
        _dirty = true;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
        }
      }
    });
  }

  void _changed() {
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 1), save);
    setState(() {});
    _follow();
  }

  /// Something may only have moved (cursor, chosen length).
  void _keyPressed() {
    if (mode == TypeMode.lyrics) _loadLyrics();
    _changed();
  }

  /// Keep the line that is being typed on the screen.
  void _follow() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final l = _layout;
        if (!mounted || l == null || !_scroll.hasClients) return;
        final at = mode == TypeMode.lyrics && _lyricNote != null && _lyricNote! < song.events.length
            ? l.rowOf[_lyricNote!]!
            : l.cursorPlace(ed.cursor.clamp(0, song.events.length)).$1;
        final pos = _scroll.position;
        final top = at.top - 8, bottom = at.top + at.height + 24;
        double? to;
        if (bottom > pos.pixels + pos.viewportDimension) to = bottom - pos.viewportDimension;
        if (top < (to ?? pos.pixels)) to = top;
        if (at == l.rows.first) to = 0;
        if (to != null) {
          to = to.clamp(0.0, pos.maxScrollExtent);
          if ((to - pos.pixels).abs() > 1) {
            _scroll.animateTo(to, duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
          }
        }
      });

  // -------------------------------------------------------------- modes

  void setMode(TypeMode m) {
    setState(() => mode = m);
    if (m == TypeMode.chords && (ed.marked == null || !song.events[ed.marked!].timed)) {
      // start on the note at the cursor, or on the first one
      if (ed.cursor >= song.events.length) ed.placeCursor(0);
      ed.placeCursor(ed.cursor);
      ed.markTimed(1);
    }
    if (m == TypeMode.lyrics) {
      ed.marked = null;
      _loadLyrics();
      _lyricsFocus.requestFocus();
    } else {
      if (m == TypeMode.notes) ed.marked = null;
      _lyricsFocus.unfocus();
      _keys.requestFocus();
    }
    setState(() {});
    _follow();
  }

  void _loadLyrics() {
    _lyricsRemembered = false;
    final t = lyricsText(song, _verse);
    if (_lyrics.text != t) {
      _lyrics.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    }
    _lyricsMoved();
  }

  void _setVerse(int v) {
    setState(() {
      _verse = v;
      _verses = math.max(_verses, v);
    });
    _loadLyrics();
    _lyricsFocus.requestFocus();
  }

  void _lyricsTyped(String t) {
    if (!_lyricsRemembered) {
      ed.remember();
      _lyricsRemembered = true;
    }
    applyLyrics(song, _verse, t);
    _changed();
  }

  void _lyricsMoved() {
    final sel = _lyrics.selection;
    if (mode != TypeMode.lyrics || !sel.isValid) return;
    final syl = splitLyrics(_lyrics.text);
    final slots = lyricSlots(song.events);
    var i = syl.indexWhere((s) => s.end >= sel.extentOffset);
    if (i < 0) i = syl.length;
    final note = i < slots.length ? slots[i] : null;
    if (note != _lyricNote) {
      setState(() => _lyricNote = note);
      _follow();
    }
  }

  // -------------------------------------------------------------- touch

  Future<void> _tapPage(Offset p) async {
    final l = _layout;
    if (l == null) return;
    if (p.dy < l.headerH) return details();
    final i = l.eventAt(p);
    if (mode == TypeMode.lyrics) {
      if (i == null) return;
      final slots = lyricSlots(song.events);
      final n = slots.lastIndexWhere((s) => s <= i);
      if (n < 0) return;
      final syl = splitLyrics(_lyrics.text);
      if (n < syl.length) {
        _lyrics.selection = TextSelection(baseOffset: syl[n].start, extentOffset: syl[n].end);
      } else {
        _lyrics.selection = TextSelection.collapsed(offset: _lyrics.text.length);
      }
      _lyricsFocus.requestFocus();
      return;
    }
    setState(() {
      if (i == null) {
        if (mode == TypeMode.notes) ed.placeCursor(l.cursorAt(p));
      } else if (mode == TypeMode.chords) {
        if (song.events[i].timed) ed.mark(i);
      } else if (ed.marked == i) {
        ed.placeCursor(i + 1); // a second touch: just the cursor
      } else {
        ed.mark(i);
      }
    });
    if (i != null && ed.marked == i && song.events[i].kind == Kind.text) await _text(i);
  }

  Future<void> _text([int? i]) async {
    final t = await showDialog<String>(
        context: context, builder: (_) => _TextDialog(i == null ? '' : song.events[i].text, isNew: i == null));
    if (!mounted) return;
    if (i != null) {
      if (t != null && t != song.events[i].text) ed.changeText(i, t);
      ed.marked = null;
    } else if (t != null && t.isNotEmpty) {
      ed.addText(t);
    }
    _changed();
  }

  Future<void> details() async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _DetailsDialog(song));
    if (ok == true && mounted) _changed();
  }

  /// A real keyboard, with the letters of the Not Angka editor.
  KeyEventResult _hardware(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || mode == TypeMode.lyrics) return KeyEventResult.ignored;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final key = e.logicalKey;
    void Function()? f;
    if (ctrl) {
      if (key == LogicalKeyboardKey.keyZ) f = ed.undo;
      if (key == LogicalKeyboardKey.keyY) f = ed.redo;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      f = () => mode == TypeMode.chords ? ed.markTimed(-1) : ed.move(-1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      f = () => mode == TypeMode.chords ? ed.markTimed(1) : ed.move(1);
    } else if (mode == TypeMode.notes) {
      if (key == LogicalKeyboardKey.backspace) f = ed.backspace;
      if (key == LogicalKeyboardKey.enter) f = ed.newLine;
      final c = e.character ?? '';
      if (f == null && c.length == 1) {
        final mid = '1234567'.indexOf(c), high = '!@#\$%^&'.indexOf(c), low = 'qwertyu'.indexOf(c);
        if (mid >= 0) f = () => ed.digit(mid + 1);
        if (high >= 0) f = () => ed.digit(high + 1, octave: 1);
        if (low >= 0) f = () => ed.digit(low + 1, octave: -1);
        final len = 'jkl'.indexOf(c);
        if (len >= 0) f = () => ed.setLevel(ed.shownLevel == len + 1 ? 0 : len + 1);
        f ??= switch (c) {
          '0' => () => ed.digit(0),
          '.' => ed.hold,
          '-' => () => ed.hold(0),
          '/' => () => ed.alter(1),
          '\\' => () => ed.alter(-1),
          '|' => () => ed.bar(Bar.single),
          '_' => () => ed.bar(Bar.double),
          '[' => () => ed.bar(Bar.open),
          ']' => () => ed.bar(Bar.close),
          '+' => () => ed.bar(Bar.end),
          'a' => ed.toggleTriplet,
          'z' => ed.toggleJoin,
          _ => null,
        };
      }
    }
    if (f == null) return KeyEventResult.ignored;
    f();
    _keyPressed();
    return KeyEventResult.handled;
  }

  // -------------------------------------------------------------- screen

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        final nav = Navigator.of(context);
        await save();
        if (_dirty && mounted) return; // not saved: stay, the message says why
        nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: InkWell(
            onTap: details,
            child: Text(song.title.isEmpty ? 'Tap to give it a title' : song.title, overflow: TextOverflow.ellipsis),
          ),
          actions: [
            IconButton(
                tooltip: 'Undo', icon: const Icon(Icons.undo), onPressed: ed.canUndo ? () => _undo(ed.undo) : null),
            IconButton(
                tooltip: 'Redo', icon: const Icon(Icons.redo), onPressed: ed.canRedo ? () => _undo(ed.redo) : null),
            TextButton(
              onPressed: () {
                song.parnumation = !song.parnumation;
                _changed();
              },
              child: Text(song.parnumation ? 'Parnumation' : 'Jianpu'),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'details') return details();
                await save();
                if (context.mounted) await widget.onShare?.call(context, song, v);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'details', child: Text('Title, key...')),
                PopupMenuItem(value: 'pdf', child: Text('Share as PDF')),
                PopupMenuItem(value: 'xml', child: Text('Share as MusicXML')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Focus(
            focusNode: _keys,
            autofocus: true,
            onKeyEvent: _hardware,
            child: Column(children: [
              Expanded(child: LayoutBuilder(builder: _page)),
              Material(
                color: cs.surfaceContainer,
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        _modes(),
                        switch (mode) {
                          TypeMode.notes => NoteKeyboard(ed: ed, changed: _keyPressed, onText: _text),
                          TypeMode.chords => ChordKeyboard(ed: ed, changed: _keyPressed),
                          TypeMode.lyrics => _lyricsBox(),
                        },
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  void _undo(void Function() f) {
    f();
    if (mode == TypeMode.chords) ed.markTimed(-1);
    _keyPressed();
  }

  Widget _modes() => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: SegmentedButton<TypeMode>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: TypeMode.notes, label: Text('Notes')),
            ButtonSegment(value: TypeMode.chords, label: Text('Chords')),
            ButtonSegment(value: TypeMode.lyrics, label: Text('Lyrics')),
          ],
          selected: {mode},
          onSelectionChanged: (s) => setMode(s.first),
        ),
      );

  Widget _page(BuildContext context, BoxConstraints box) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pad = box.maxWidth > 600 ? 28.0 : 12.0;
    final width = box.maxWidth - 2 * pad;
    final l = _layout = SongLayout(song, width, scale: (width / 600).clamp(0.85, 1.5));
    final colors = PageColors(cs.onSurface, dark ? const Color(0xFFFF8A80) : const Color(0xFFC62828),
        cs.onSurface.withValues(alpha: 0.35), cs.primary, cs.primary.withValues(alpha: 0.2));
    return SingleChildScrollView(
      controller: _scroll,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _tapPage(d.localPosition - Offset(pad, 12)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(pad, 12, pad, 40),
          child: Stack(children: [
            CustomPaint(
              size: Size(width, math.max(l.height, box.maxHeight - 52)),
              painter: _PagePainter(
                l,
                colors,
                cursor: mode == TypeMode.notes && ed.marked == null ? ed.cursor : null,
                marked: mode == TypeMode.lyrics ? _lyricNote : ed.marked,
              ),
            ),
            if (song.events.isEmpty)
              Positioned(
                left: 0,
                right: 0,
                top: l.headerH + 90 * l.scale,
                child: Text(
                  'Type the numbers below.\nSlide a number up for a dot above, down for a dot below.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _lyricsBox() {
    final spare = song.spareLyrics[_verse];
    final notes = lyricSlots(song.events).length;
    final n = splitLyrics(_lyrics.text).length;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var v = 1; v <= _verses; v++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ChoiceChip(
                      label: Text('Verse $v'), selected: v == _verse, showCheckmark: false, onSelected: (_) => _setVerse(v)),
                ),
              if (_verses < 9)
                IconButton(
                    tooltip: 'Add a verse', icon: const Icon(Icons.add), onPressed: () => _setVerse(_verses + 1)),
            ]),
          ),
        ),
        Text(
          spare == null ? '$n / $notes notes' : '${n - notes} more than notes',
          style: TextStyle(color: spare == null ? null : Theme.of(context).colorScheme.error),
        ),
        const SizedBox(width: 8),
      ]),
      const SizedBox(height: 4),
      TextField(
        controller: _lyrics,
        focusNode: _lyricsFocus,
        onChanged: _lyricsTyped,
        minLines: 2,
        maxLines: 4,
        autocorrect: false,
        enableSuggestions: true,
        keyboardType: TextInputType.multiline,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          isDense: true,
          hintText: 'Tu-han ka-si-ha-ni ka-mi   /   上主求祢垂憐',
          helperText: 'space or -  next note     _  skip a note     ~  two syllables on one note',
        ),
      ),
    ]);
  }
}

class _PagePainter extends CustomPainter {
  final SongLayout l;
  final PageColors colors;
  final int? cursor, marked;
  _PagePainter(this.l, this.colors, {this.cursor, this.marked});

  @override
  void paint(Canvas canvas, Size size) {
    l.paintHeader(canvas, colors);
    for (final r in l.rows) {
      l.paintRow(canvas, r, colors, editing: true, cursor: cursor, marked: marked);
    }
  }

  @override
  bool shouldRepaint(_PagePainter o) => true; // a new layout for every change
}

class _TextDialog extends StatefulWidget {
  final String text;
  final bool isNew;
  const _TextDialog(this.text, {required this.isNew});

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.isNew ? 'Add text' : 'Change text'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.isNew)
            Wrap(spacing: 8, children: [
              for (final t in const ['Reff:', 'Verse:', '副歌', 'Coda', 'Fine', 'D.C.', '1.', '2.'])
                ActionChip(label: Text(t), onPressed: () => Navigator.pop(context, t)),
            ]),
          TextField(
              controller: _text, autofocus: !widget.isNew, onSubmitted: (v) => Navigator.pop(context, v.trim())),
        ]),
        actions: [
          if (!widget.isNew) TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _text.text.trim()), child: const Text('OK')),
        ],
      );
}

class _DetailsDialog extends StatefulWidget {
  final TypedSong song;
  const _DetailsDialog(this.song);

  @override
  State<_DetailsDialog> createState() => _DetailsDialogState();
}

class _DetailsDialogState extends State<_DetailsDialog> {
  late final _title = TextEditingController(text: widget.song.title);
  late final _composer = TextEditingController(text: widget.song.composer);
  late final _time = TextEditingController(text: widget.song.time);
  late String _key = widget.song.key;
  late int _group = widget.song.beatGroup;

  @override
  void dispose() {
    _title.dispose();
    _composer.dispose();
    _time.dispose();
    super.dispose();
  }

  void _ok() {
    widget.song
      ..title = _title.text.trim()
      ..composer = _composer.text.trim()
      ..time = _time.text.trim()
      ..key = _key
      ..beatGroup = _group;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Title and key'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                  controller: _title,
                  autofocus: widget.song.title.isEmpty,
                  decoration: const InputDecoration(labelText: 'Title')),
              TextField(controller: _composer, decoration: const InputDecoration(labelText: 'Composer')),
              const SizedBox(height: 14),
              const Text('1 ='),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 2, children: [
                for (final k in const ['C', 'Db', 'D', 'Eb', 'E', 'F', 'F#', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B'])
                  ChoiceChip(
                      label: Text(prettyKey(k)),
                      selected: _key == k,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _key = k)),
              ]),
              const SizedBox(height: 14),
              const Text('Join the short notes'),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [
                for (final (g, name) in const [(24, 'per beat'), (48, 'per 2 beats'), (36, 'per 3 half beats (6/8)')])
                  ChoiceChip(
                      label: Text(name),
                      selected: _group == g,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _group = g)),
              ]),
              TextField(
                controller: _time,
                decoration: const InputDecoration(
                    labelText: 'Time, e.g. 4/4 (may stay empty)',
                    helperText: 'Only printed under the title. You type the bar lines yourself.',
                    helperMaxLines: 2),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _ok, child: const Text('OK')),
        ],
      );
}
