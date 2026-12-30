// Full-screen viewer for a song list: every page of every song, in list order.
//   tap anywhere            -> next page (or next pair of pages)
//   swipe left-to-right     -> previous page (right-to-left also goes forward)
//   two fingers             -> zoom + move (also while drawing); zoom resets on page change
//   one finger when zoomed  -> move around (no page swipe)
//   back gesture / button   -> previous page; on the first page it closes
//   long-press or ⋮ button  -> menu: light / dark / sepia, two pages, draw, jump to a song, close
//   pen button              -> draw mode (pens, highlighter, 3 thicknesses, eraser, undo); ink
//                              is saved per song in this list (lists.json), the PDF is unchanged
//   拼 / ㄅ button (draw mode) -> touch a Chinese character: its pinyin / zhuyin is written above
//                              it (stored like ink); touch a reading to change it
//   T button (draw mode)    -> touch the page and type; touch the text to change it. With 拼 or T
//                              on, drag a reading / text to move it
//   menu > save drawings to this song -> the list's ink of that song moves to the sheet itself
//                              (sheet_marks.json): shown in every list, performance mode and
//                              the Library; still editable (erase) from any list
//   menu > rotate / crop    -> per sheet, in every list (page_layout.json); copy a page to
//                              show e.g. the left and right half of a booklet page separately
//   menu > jump button      -> pink box on the page; tap = go to a page of this or another song
//                              of the list. Practice: drag to move, corner to resize, long-press
//                              to change / delete. "In every list" stores it with the sheet.
//   menu > registration mark -> blue box with the number you type (e.g. the Hauptwerk
//                              combination) in a size you choose; tap = its stops, long-press =
//                              edit. Stored with the sheet; only the chosen organ's marks show.
//   performance mode        -> the list's saved screens (performance_editor.dart): areas with
//                              pages of any songs; locked (no moving), drawings + jumps shown
// Also opened from the Library for one song (adhoc list, not saved): drawings and jumps made
// there belong to the sheet itself.
// Gestures are read from raw pointers (Listener) instead of PageView/InteractiveViewer so
// pinch, swipe, tap and drawing never fight in the gesture arena.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../page_layout.dart';
import '../page_reader.dart';
import '../organs.dart';
import '../performance.dart';
import '../registrations.dart';
import '../setlists.dart';
import '../sheet_marks.dart';
import 'crop_editor.dart';
import 'lists_screen.dart' show addSongsToList;
import 'page_canvas.dart';
import 'perf_layout.dart';
import 'performance_editor.dart';
import 'reading_dialog.dart';
import 'registration_editor.dart';
import 'viewers.dart';

class _Page {
  final int item; // index in the list
  final PdfDocument? doc; // null: file missing / unreadable
  final SheetPage view; // which PDF page, rotated / cropped how
  final int index; // position among the shown pages of this sheet (0-based)
  final int count; // shown pages of this sheet
  final double pageAspect; // unrotated width / height of the PDF page
  _Page(this.item, this.doc, this.view, this.index, this.count, this.pageAspect);

  int get pageNumber => view.page;
  double get aspect => view.shownAspect(pageAspect);
}


/// One step of performance mode: a saved screen, or (pages nobody laid out) a normal page /
/// two-page view. [pages] = the indices in _pages it shows (for a screen: the ones its areas show).
class _Shown {
  final PerfScreen? screen;
  final List<int> pages;
  _Shown(this.screen, this.pages);
}

class SetlistViewer extends StatefulWidget {
  final String listId;
  final int startItem;

  /// A list that is not saved (Library: one song). Drawings go to the sheet itself.
  final SetList? adhoc;
  const SetlistViewer({super.key, this.listId = '', this.startItem = 0, this.adhoc});

  @override
  State<SetlistViewer> createState() => _SetlistViewerState();
}

class _SetlistViewerState extends State<SetlistViewer> {
  final _docs = <PdfDocument>[];
  List<PdfDocument?> _itemDocs = [];
  PageLayouts? _layouts;
  SheetMarks? _marks;
  GeneralRegs? _gen;
  List<SetList> _all = [];
  SetList? _list;
  List<_Page>? _pages;
  List<List<int>> _views = []; // each view = 1 or 2 indices into _pages
  List<_Shown> _seq = []; // performance mode: saved screens + the other pages, in list order
  int _view = 0;
  int _dir = 1; // direction of the last page turn (slide animation)

  // zoom (per view, reset on page change)
  double _scale = 1;
  Offset _offset = Offset.zero;
  int _renderScale = 1; // render pages sharper when zoomed in
  Size _viewSize = Size.zero;

  // raw gesture tracking
  final _ptrs = <int, Offset>{};
  Offset? _downPos;
  DateTime _downTime = DateTime.now();
  bool _multi = false, _moved = false, _longFired = false;
  Timer? _longTimer;
  double? _pinchD0;
  double _s0 = 1;
  Offset _t0 = Offset.zero, _f0 = Offset.zero;
  bool _showInfo = true;
  int _infoToken = 0;

  // drawing
  bool _drawing = false;
  String _tool = 'pen'; // pen | highlight | eraser | reading | text
  CharFinder? _finder; // made at the first use of the reading tool
  int _penColor = pens.first;
  int _thickness = 1; // index into _penWidths / _highlightWidths
  final _undo = <VoidCallback>[];
  Timer? _saveTimer;
  bool _dirty = false; // lists.json
  bool _marksDirty = false; // sheet_marks.json

  // a finger came down on a jump box (song index, box): set by the box before our handler runs
  (int, PageMark)? _jumpHit;
  bool _jumpDragged = false; // ...and moved it (practice): no jump

  List<SetItem> get _items => _list?.items ?? const [];
  bool get _adhoc => widget.adhoc != null;
  bool get _hasPerf => !_adhoc && (_list?.perf?.screens.isNotEmpty ?? false);
  bool get _perf => _hasPerf && _list!.perfOn;
  int get _count => _perf ? _seq.length : _views.length;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _open();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _longTimer?.cancel();
    _finder?.close();
    if (_dirty && !_adhoc) saveLists(_all);
    if (_marksDirty) _marks?.save();
    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    for (final d in _docs) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _open() async {
    if (widget.adhoc != null) {
      _list = widget.adhoc;
    } else {
      _all = await loadLists();
      _list = _all.where((l) => l.id == widget.listId).firstOrNull;
    }
    _layouts = await PageLayouts.load();
    _marks = await SheetMarks.load();
    _gen = await GeneralRegs.load();
    final docs = <PdfDocument?>[];
    for (var i = 0; i < _items.length; i++) {
      PdfDocument? doc;
      try {
        if (await _items[i].pdf.exists()) {
          doc = await PdfDocument.openFile(_items[i].pdf.path);
          _docs.add(doc);
        }
      } catch (_) {
        doc = null;
      }
      docs.add(doc);
    }
    if (!mounted) return;
    _itemDocs = docs;
    _buildPages();
    final start = _pages!.indexWhere((p) => p.item == widget.startItem);
    final view = _perf ? _screenOf(widget.startItem, 0).clamp(0, _count - 1) : _viewOf(start < 0 ? 0 : start);
    setState(() => _view = view);
    _flashInfo();
  }

  static double _aspectOf(PdfDocument doc, int page) {
    final pg = doc.pages[page - 1];
    return pg.height > 0 && pg.width > 0 ? pg.width / pg.height : 210 / 297;
  }

  /// Every shown page of every song, following each sheet's saved layout.
  void _buildPages() {
    final pages = <_Page>[];
    for (var i = 0; i < _items.length; i++) {
      final doc = _itemDocs[i];
      final n = doc?.pages.length ?? 0;
      if (doc == null || n == 0) {
        pages.add(_Page(i, null, const SheetPage(1), 0, 1, 210 / 297));
        continue;
      }
      final views = _layouts!.viewsOf(_items[i].file, n);
      for (var v = 0; v < views.length; v++) {
        pages.add(_Page(i, doc, views[v], v, views.length, _aspectOf(doc, views[v].page)));
      }
    }
    _pages = pages;
    _buildViews();
  }

  /// One page per view, or pairs 1-2, 3-4... Every song starts on a new view.
  void _buildViews() {
    final pages = _pages!;
    final views = <List<int>>[];
    for (var i = 0; i < pages.length; i++) {
      final pairWithPrevious = twoPages.value &&
          views.isNotEmpty &&
          views.last.length == 1 &&
          pages[views.last.first].item == pages[i].item;
      if (pairWithPrevious) {
        views.last.add(i);
      } else {
        views.add([i]);
      }
    }
    _views = views;
    _buildSeq();
  }

  /// Performance mode follows the whole list: every page not on a saved screen is shown as in
  /// practice mode; a saved screen comes at the place of its earliest page in the list (screens
  /// whose songs are no longer in the list come last).
  void _buildSeq() {
    final seq = <_Shown>[];
    if (_hasPerf && _pages != null) {
      final pages = _pages!;
      final covered = <int>{};
      final anchored = <int, List<_Shown>>{};
      final loose = <_Shown>[];
      for (final sc in _list!.perf!.screens) {
        final idx = <int>[];
        for (final c in sc.cells) {
          if (c == null) continue;
          final i = _items.indexWhere((x) => x.id == c.item);
          if (i < 0) continue;
          for (var k = 0; k < pages.length; k++) {
            if (pages[k].item == i && pages[k].pageNumber == c.view.page) idx.add(k);
          }
        }
        covered.addAll(idx);
        if (idx.isEmpty) {
          loose.add(_Shown(sc, idx));
        } else {
          anchored.putIfAbsent(idx.reduce((a, b) => a < b ? a : b), () => []).add(_Shown(sc, idx));
        }
      }
      for (final v in _views) {
        var rest = <int>[];
        for (final k in v) {
          final here = anchored.remove(k);
          if (here != null) {
            if (rest.isNotEmpty) seq.add(_Shown(null, rest));
            rest = [];
            seq.addAll(here);
          }
          if (!covered.contains(k)) rest.add(k);
        }
        if (rest.isNotEmpty) seq.add(_Shown(null, rest));
      }
      seq.addAll(loose);
    }
    _seq = seq;
  }

  int _viewOf(int page) {
    final v = _views.indexWhere((v) => v.contains(page));
    return v < 0 ? 0 : v;
  }

  _Page get _current => _pages![_views[_view].first];

  /// The first area of the current performance screen that shows a song: (song index, page).
  (int, int)? get _firstCell {
    final e = _seq[_view];
    if (e.screen == null) return (_pages![e.pages.first].item, _pages![e.pages.first].pageNumber);
    for (final c in e.screen!.cells) {
      if (c == null) continue;
      final i = _items.indexWhere((x) => x.id == c.item);
      if (i >= 0) return (i, c.view.page);
    }
    return null;
  }

  int get _curItem => _perf ? (_firstCell?.$1 ?? 0) : _current.item;

  /// The first performance screen showing [page] of song [item] (page 0 or not found: any of
  /// its pages); -1 if the song is on no screen.
  int _screenOf(int item, int page) {
    if (!_hasPerf || item < 0 || item >= _items.length) return -1;
    final p = _pages!;
    var s = page < 1 ? -1 : _seq.indexWhere((e) => e.pages.any((k) => p[k].item == item && p[k].pageNumber == page));
    if (s < 0) s = _seq.indexWhere((e) => e.pages.any((k) => p[k].item == item));
    return s;
  }

  /// Index in _pages of [page] of song [item] (or its first page).
  int _pageIndexOf(int item, int page) {
    var i = _pages!.indexWhere((p) => p.item == item && p.pageNumber == page);
    if (i < 0) i = _pages!.indexWhere((p) => p.item == item);
    return i < 0 ? 0 : i;
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));

  void _flashInfo() {
    final token = ++_infoToken;
    setState(() => _showInfo = true);
    Future.delayed(const Duration(milliseconds: 2500), () {
      if (mounted && token == _infoToken) setState(() => _showInfo = false);
    });
  }

  void _go(int view) {
    if (view < 0 || view >= _count || view == _view) return;
    final before = _curItem;
    _dir = view > _view ? 1 : -1;
    _view = view;
    _resetZoom();
    _readAhead();
    if (_curItem != before && !_drawing) {
      _flashInfo();
    } else {
      setState(() {});
    }
  }

  void _resetZoom() {
    _scale = 1;
    _offset = Offset.zero;
    _renderScale = 1;
  }

  void _next() {
    if (_view >= _count - 1) {
      _snack('End of the list');
      return;
    }
    _go(_view + 1);
  }

  void _setTwoPages(bool on) {
    final keep = _views[_view].first;
    twoPages.value = on;
    savePrefs();
    _buildViews();
    _resetZoom();
    setState(() => _view = _viewOf(keep));
  }

  /// Practice <-> performance, staying at (about) the same song and page.
  void _setPerf(bool on) {
    if (on == _perf || (on && !_hasPerf)) return;
    final (item, page) = _perf ? (_firstCell ?? (0, 1)) : (_current.item, _current.pageNumber);
    _list!.perfOn = on;
    _buildSeq();
    _dirty = true;
    _save();
    _resetZoom();
    setState(() => _view = on ? _screenOf(item, page).clamp(0, _count - 1) : _viewOf(_pageIndexOf(item, page)));
  }

  Future<void> _editPerf() async {
    await showPerformanceEditor(context,
        list: _list!, all: _all, docs: _itemDocs, layouts: _layouts!, marks: _marks!, screen: _viewSize);
    if (!mounted) return;
    _buildSeq();
    if (!_perf && _hasPerf) {
      final on = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Switch to performance mode?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Performance mode')),
          ],
        ),
      );
      if (on == true && mounted) {
        _setPerf(true);
        return;
      }
    }
    if (!mounted) return;
    _resetZoom();
    setState(() => _view = _view.clamp(0, _count - 1));
  }

  void _setMode(String mode) {
    colorMode.value = mode;
    savePrefs();
    setState(() {});
  }

  // ---------------------------------------------------------------- ink

  // In a list new strokes go to the list (SetItem.ink); the sheet's own ink (sheet_marks.json)
  // is shown underneath and can be erased too. In the Library viewer strokes go to the sheet.
  List<Stroke> _ownInk(int i, int page) =>
      _adhoc ? _marks!.inkOf(_items[i].file, page) : _items[i].ink.putIfAbsent(page, () => []);
  List<Stroke> _peekOwn(int i, int page) =>
      _adhoc ? _marks!.peekInk(_items[i].file, page) : _items[i].ink[page] ?? const [];
  List<Stroke> _under(int i, int page) => _adhoc ? const [] : _marks!.peekInk(_items[i].file, page);

  void _changed() {
    _dirty = !_adhoc;
    _marksDirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _save);
    setState(() {});
  }

  Future<void> _save() async {
    _saveTimer?.cancel();
    final lists = _dirty && !_adhoc, marks = _marksDirty;
    _dirty = _marksDirty = false;
    if (lists) await saveLists(_all);
    if (marks) await _marks?.save();
  }

  void _addStroke(int item, int page, Stroke s) {
    final list = _ownInk(item, page);
    list.add(s);
    _undo.add(() => list.remove(s));
    _changed();
  }

  void _eraseStroke(int item, int page, Stroke s) {
    var list = _ownInk(item, page);
    if (!list.contains(s)) list = _marks!.inkOf(_items[item].file, page);
    final i = list.indexOf(s);
    if (i < 0) return;
    list.removeAt(i);
    _undo.add(() => list.insert(i.clamp(0, list.length), s));
    _changed();
  }

  // ---------------------------------------------------------------- pinyin / zhuyin

  /// The reading or text tool touched page [page] of song [i] at [at] (fractions of the page).
  Future<void> _readingTap(int i, PdfDocument doc, int page, int turns, Offset at, Size size) async {
    List<Stroke> shown() => [..._peekOwn(i, page), ..._under(i, page)];
    final old = labelAt(shown(), at, size);
    if (old != null) return old.text != null ? _changeText(i, page, old) : _changeReading(i, page, old);
    if (_tool == 'text') return _addText(i, page, turns, at);
    final finder = _finder ??= CharFinder();
    final color = _penColor;
    final scale = readingScales[_thickness];
    final wait = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _snack('Reading the page...');
    });
    FoundReading? found;
    try {
      found = await finder.find(doc, _items[i].file, page, turns, at, scale);
    } catch (e) {
      if (mounted) _snack('Could not read this page: $e');
      return;
    } finally {
      wait.cancel();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (found == null) {
      _snack('No Chinese character recognised there. Zoom in and touch its middle.');
      return;
    }
    // touched a character that already has its reading: change that one
    final f = found;
    final same = labelAt(shown().where((s) => s.reading != null), f.center, size);
    if (same != null) return _changeReading(i, page, same);
    _addStroke(i, page, Stroke(color, f.size * scale, false, [f.center], reading: f.reading, char: f.char, turns: turns));
  }

  /// Reads the shown page(s) ahead, so the first touch is quick.
  void _readAhead() {
    if (!_drawing || _tool != 'reading' || _perf) return;
    final finder = _finder ??= CharFinder();
    for (final k in _views[_view]) {
      final p = _pages![k];
      if (p.doc != null) finder.prepare(p.doc!, _items[p.item].file, p.view.page, p.view.turns).ignore();
    }
  }

  Future<void> _changeReading(int i, int page, Stroke s) async {
    final dict = await readingDict();
    if (!mounted) return;
    final pick = await showDialog<ReadingChoice>(context: context, builder: (_) => ReadingDialog(dict, s.char, s.reading!));
    if (pick == null || !mounted) return;
    if (pick.reading.isEmpty) return _eraseStroke(i, page, s);
    _replaceStroke(i, page, s,
        Stroke(s.color, s.width, false, [...s.points], reading: pick.reading, char: pick.char, turns: s.turns));
  }

  Future<String?> _askText(String old) => showDialog<String>(context: context, builder: (_) => TextDialog(old));

  Future<void> _addText(int i, int page, int turns, Offset at) async {
    final color = _penColor, size = textSizes[_thickness];
    final t = await _askText('');
    if (t == null || t.isEmpty || !mounted) return;
    _addStroke(i, page, Stroke(color, size, false, [at], text: t, turns: turns));
  }

  Future<void> _changeText(int i, int page, Stroke s) async {
    final t = await _askText(s.text!);
    if (t == null || t == s.text || !mounted) return;
    if (t.isEmpty) return _eraseStroke(i, page, s);
    _replaceStroke(i, page, s, Stroke(s.color, s.width, false, [...s.points], text: t, turns: s.turns));
  }

  /// A reading / text was dragged from [from] to where it is now.
  void _labelMoved(Stroke s, Offset from) {
    _undo.add(() => s.points[0] = from);
    _changed();
  }

  void _replaceStroke(int i, int page, Stroke s, Stroke n) {
    var list = _ownInk(i, page);
    if (!list.contains(s)) list = _marks!.inkOf(_items[i].file, page);
    final at = list.indexOf(s);
    if (at < 0) return;
    list[at] = n;
    _undo.add(() {
      final k = list.indexOf(n);
      if (k >= 0) list[k] = s;
    });
    _changed();
  }

  /// "Save drawings to this song": move song [i]'s ink in this list onto the sheet itself.
  Future<void> _inkToSong(int i) async {
    final item = _items[i];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Save drawings to this song?'),
        content: Text('The drawings on "${item.title}" move from this list to the song itself: '
            'they show in every list, in performance mode and in the Library. '
            'You can still erase or add to them from any list.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save to song')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _marks!.takeInkFrom(item);
    _undo.clear();
    _dirty = true;
    _marksDirty = true;
    await _save();
    if (!mounted) return;
    setState(() {});
    _snack('Drawings saved to "${item.title}"');
  }

  // ---------------------------------------------------------------- jump buttons

  List<PageMark> _jumpsFor(int i, int page) {
    final it = _items[i];
    return [
      for (final m in _marks!.regs[it.file] ?? const <RegMark>[])
        if (m.page == page && m.reg.organ == currentOrgan.value) RegMarkView(m, regLabel(m, _gen!)),
      for (final j in _marks!.jumps[it.file] ?? const <Jump>[])
        if (j.page == page) JumpMark(j, true, _jumpLabel(i, j)),
      if (!_adhoc)
        for (final j in it.jumps)
          if (j.page == page) JumpMark(j, false, _jumpLabel(i, j)),
    ];
  }

  String _jumpLabel(int i, Jump j) {
    if (j.toItem.isEmpty || j.toItem == _items[i].id) return '→ p.${j.toPage}';
    final t = _items.indexWhere((x) => x.id == j.toItem);
    if (t < 0) return '→ ?';
    final title = _items[t].title;
    return '→ ${t + 1}. ${title.length > 18 ? '${title.substring(0, 17)}…' : title} p.${j.toPage}';
  }

  void _doJump(int i, Jump j) {
    final t = j.toItem.isEmpty ? i : _items.indexWhere((x) => x.id == j.toItem);
    if (t < 0) return _snack('The song of this jump is not in the list any more');
    if (_perf) {
      final s = _screenOf(t, j.toPage);
      if (s < 0) return _snack('That song is not on the performance screens');
      _go(s);
    } else {
      _go(_viewOf(_pageIndexOf(t, j.toPage)));
    }
  }

  /// New jump on page [on] of song [i], or change / delete [existing].
  Future<void> _jumpEditor(int i, {_Page? on, JumpMark? existing}) async {
    var target = existing == null || existing.jump.toItem.isEmpty
        ? i
        : _items.indexWhere((x) => x.id == existing.jump.toItem).clamp(0, _items.length - 1);
    var page = existing?.jump.toPage ?? 1;
    var every = _adhoc || (existing?.everyList ?? false);
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, setSheet) {
        final n = _itemDocs[target]?.pages.length ?? 1;
        page = page.clamp(1, n < 1 ? 1 : n);
        final same = target == i;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(existing == null ? 'New jump button' : 'Jump button',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              Row(children: [
                const Text('Song: '),
                Expanded(
                  child: DropdownButton<int>(
                    isExpanded: true,
                    value: target,
                    items: [
                      for (var t = 0; t < _items.length; t++)
                        if (!_adhoc || t == i)
                          DropdownMenuItem(
                              value: t, child: Text('${t + 1}. ${_items[t].title}', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setSheet(() {
                      target = v ?? target;
                      if (target != i) every = false;
                    }),
                  ),
                ),
              ]),
              Row(children: [
                const Text('Page: '),
                DropdownButton<int>(
                  value: page,
                  items: [for (var q = 1; q <= (n < 1 ? 1 : n); q++) DropdownMenuItem(value: q, child: Text('$q'))],
                  onChanged: (v) => setSheet(() => page = v ?? page),
                ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('In every list'),
                subtitle: Text(_adhoc
                    ? 'Saved with the song (Library)'
                    : same
                        ? 'On: saved with the song. Off: only in this list'
                        : 'Only for a jump inside the same song'),
                value: every,
                onChanged: _adhoc || !same ? null : (v) => setSheet(() => every = v),
              ),
              const SizedBox(height: 8),
              Row(children: [
                if (existing != null)
                  TextButton.icon(
                    onPressed: () => Navigator.pop(c, 'delete'),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete'),
                  ),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Save')),
              ]),
            ]),
          ),
        );
      }),
    );
    if (r == null || !mounted) return;
    final file = _items[i].file;
    List<Jump> store(bool everyList) => everyList ? _marks!.jumpsOf(file) : _items[i].jumps;
    final toItem = target == i ? '' : _items[target].id;
    if (existing != null) {
      store(existing.everyList).remove(existing.jump);
      if (r == 'save') {
        existing.jump
          ..toItem = toItem
          ..toPage = page;
        store(every).add(existing.jump);
      }
    } else if (on != null) {
      // a box in the middle of the part of the page that is shown
      final c = rotateCrop(on.view.crop, (4 - on.view.turns) % 4).center;
      var b = Rect.fromCenter(center: c, width: 0.18, height: 0.06);
      b = b.shift(Offset(b.left < 0 ? -b.left : (b.right > 1 ? 1 - b.right : 0),
          b.top < 0 ? -b.top : (b.bottom > 1 ? 1 - b.bottom : 0)));
      store(every).add(Jump(on.pageNumber, b, toItem, page));
    }
    _changed();
  }

  // ---------------------------------------------------------------- registration marks

  Future<void> _addReg(_Page on) async {
    final c = rotateCrop(on.view.crop, (4 - on.view.turns) % 4).center;
    var b = Rect.fromCenter(center: c, width: 0.12, height: 0.05);
    b = b.shift(Offset(b.left < 0 ? -b.left : (b.right > 1 ? 1 - b.right : 0),
        b.top < 0 ? -b.top : (b.bottom > 1 ? 1 - b.bottom : 0)));
    final m = RegMark(on.pageNumber, b, Registration(shortId(), currentOrgan.value));
    final r = await showRegMarkEditor(context, m, _gen!, isNew: true);
    await _gen!.save();
    if (r != 'save' || !mounted) return;
    _marks!.regsOf(_items[on.item].file).add(m);
    _changed();
  }

  Future<void> _editReg(int i, RegMark m) async {
    final r = await showRegMarkEditor(context, m, _gen!);
    await _gen!.save();
    if (r == null || !mounted) return;
    if (r == 'delete') _marks!.regsOf(_items[i].file).remove(m);
    _changed();
  }

  void _showReg(int i, RegMark m) => showRegView(context, m, _gen!, onEdit: _perf ? null : () => _editReg(i, m));

  /// Add the song on screen to another list (not this one: its pages are already loaded).
  Future<void> _addToList(int i) async {
    await _save(); // the viewer's lists are saved again by addSongsToList
    if (!mounted) return;
    final it = _items[i];
    await addSongsToList(context, const [],
        items: [SetItem(it.file, it.title)], lists: _adhoc ? null : _all, exclude: _adhoc ? '' : _list!.id);
  }

  void _setOrgan(String id) {
    currentOrgan.value = id;
    savePrefs();
    setState(() {});
  }

  void _startDrawing() {
    setState(() {
      _drawing = true;
      _showInfo = false;
    });
  }

  void _stopDrawing() {
    setState(() => _drawing = false);
    _undo.clear();
    _save();
  }

  // ---------------------------------------------------------------- rotate / crop / copy

  /// Change the shown pages of the sheet of [p] and keep showing (about) the same page.
  Future<void> _editLayout(_Page p, List<SheetPage> Function(List<SheetPage>) change, {int focus = 0}) async {
    final item = _items[p.item];
    final n = p.doc!.pages.length;
    final views = change(List.of(_layouts!.viewsOf(item.file, n)));
    if (views.isEmpty) return;
    _layouts!.set(item.file, views, n);
    await _layouts!.save();
    if (!mounted) return;
    _buildPages();
    final target = _pages!.indexWhere((q) => q.item == p.item && q.index == (p.index + focus).clamp(0, views.length - 1));
    _resetZoom();
    setState(() => _view = _viewOf(target < 0 ? 0 : target));
  }

  Future<void> _cropPage(_Page p) async {
    final r = await showCropEditor(
      context,
      page: PdfPageView(
        document: p.doc!,
        pageNumber: p.pageNumber,
        decoration: const BoxDecoration(color: Colors.white),
      ),
      aspect: p.pageAspect,
      turns: p.view.turns,
      crop: p.view.crop,
      title: 'Page ${p.pageNumber} of ${_items[p.item].title}',
    );
    if (r == null) return;
    await _editLayout(p, (v) => v..[p.index] = p.view.copyWith(turns: r.turns, crop: r.crop));
  }

  Future<void> _copyPage(_Page p) => _editLayout(p, (v) => v..insert(p.index + 1, p.view), focus: 1);

  Future<void> _removeCopy(_Page p) => _editLayout(p, (v) => v..removeAt(p.index));

  /// Hide a page (or a copy) of this sheet in the viewer, in every list. The PDF is unchanged;
  /// "Reset" brings every page back.
  Future<void> _deletePage(_Page p) async {
    if (p.count <= 1) return _snack('This is the only page of the sheet');
    final copy = _pages!.where((q) => q.item == p.item && q.pageNumber == p.pageNumber).length > 1;
    if (!copy) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Hide page ${p.pageNumber} of "${_items[p.item].title}"?'),
          content: const Text('In every list. The PDF is not changed; Menu → Reset shows it again.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hide')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await _removeCopy(p);
  }

  Future<void> _resetSheet(_Page p) => _editLayout(p, (v) {
        final n = p.doc!.pages.length;
        return [for (var i = 1; i <= n; i++) SheetPage(i)];
      });

  // ---------------------------------------------------------------- gestures

  Offset _clampOffset(Offset t, double s) {
    final w = _viewSize.width, h = _viewSize.height;
    return Offset(t.dx.clamp(w - w * s, 0.0), t.dy.clamp(h - h * s, 0.0));
  }

  void _startPinch() {
    final pts = _ptrs.values.take(2).toList();
    _pinchD0 = (pts[0] - pts[1]).distance;
    _s0 = _scale;
    _t0 = _offset;
    _f0 = (pts[0] + pts[1]) / 2;
  }

  void _pointerDown(PointerDownEvent e) {
    _ptrs[e.pointer] = e.localPosition;
    if (_ptrs.length == 1) {
      _downPos = e.localPosition;
      _downTime = DateTime.now();
      _multi = _moved = _longFired = false;
      _longTimer?.cancel();
      if (!_drawing) {
        _longTimer = Timer(const Duration(milliseconds: 550), () {
          if (_ptrs.length == 1 && !_moved && !_multi) {
            _longFired = true;
            final hit = _jumpHit;
            final mark = hit?.$2;
            if (hit != null && !_perf && mark is JumpMark) {
              _jumpEditor(hit.$1, existing: mark);
            } else if (hit != null && !_perf && mark is RegMarkView) {
              _editReg(hit.$1, mark.mark);
            } else {
              _menu();
            }
          }
        });
      }
    } else {
      _multi = true;
      _longTimer?.cancel();
      if (_ptrs.length == 2) _startPinch();
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    final prev = _ptrs[e.pointer];
    if (prev == null) return;
    _ptrs[e.pointer] = e.localPosition;
    if (_downPos != null && (e.localPosition - _downPos!).distance > 18) {
      _moved = true;
      _longTimer?.cancel();
    }
    if (_ptrs.length >= 2 && _pinchD0 != null && _pinchD0! > 0) {
      final pts = _ptrs.values.take(2).toList();
      final d = (pts[0] - pts[1]).distance;
      final f = (pts[0] + pts[1]) / 2;
      final s = (_s0 * d / _pinchD0!).clamp(1.0, 4.0);
      final content = (_f0 - _t0) / _s0; // the point under the fingers stays under them
      setState(() {
        _scale = s;
        _offset = _clampOffset(f - content * s, s);
      });
    } else if (_ptrs.length == 1 && _scale > 1.01 && !_drawing && (_jumpHit == null || _perf)) {
      setState(() => _offset = _clampOffset(_offset + (e.localPosition - prev), _scale));
    }
  }

  void _pointerUp(PointerEvent e) {
    if (_ptrs.remove(e.pointer) == null) return;
    if (_ptrs.length < 2) _pinchD0 = null;
    if (_ptrs.length >= 2) _startPinch();
    if (_ptrs.isNotEmpty) return;
    _longTimer?.cancel();
    // the whole gesture is finished
    final hit = _jumpHit, dragged = _jumpDragged;
    _jumpHit = null;
    _jumpDragged = false;
    if (_scale < 1.03) _resetZoom();
    _renderScale = _scale > 1.5 ? 2 : 1;
    setState(() {});
    if (_multi || _longFired || _drawing || e is PointerCancelEvent) return;
    final d = e.localPosition - (_downPos ?? e.localPosition);
    final quick = DateTime.now().difference(_downTime) < const Duration(milliseconds: 450);
    if (hit != null) {
      if (!dragged && !_moved && quick) {
        final mark = hit.$2;
        if (mark is JumpMark) return _doJump(hit.$1, mark.jump);
        if (mark is RegMarkView) return _showReg(hit.$1, mark.mark);
      }
      if (!_perf) return; // the box was moved
    }
    if (!_moved && quick) {
      _next();
    } else if (_scale <= 1.01 && d.dx.abs() > 60 && d.dx.abs() > 1.5 * d.dy.abs()) {
      d.dx > 0 ? _go(_view - 1) : _next();
    }
  }

  // ---------------------------------------------------------------- menu

  /// Compact menu: one small grid of buttons, fits without scrolling. The song list is
  /// behind "Songs"; page actions ask "left / right" when two pages are shown.
  Future<void> _menu() async {
    final current = _curItem;
    final shown = _perf ? <_Page>[] : [for (final i in _views[_view]) _pages![i]].where((p) => p.doc != null).toList();
    final hasCopy = shown.any((p) => _pages!.where((q) => q.item == p.item && q.pageNumber == p.pageNumber).length > 1);
    VoidCallback? action;
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setSheet) {
        void run(VoidCallback a) {
          action = a;
          Navigator.pop(c);
        }

        void page(Future<void> Function(_Page) f, {bool Function(_Page)? only}) => run(() async {
              final p = await _pickShown([for (final p in shown) if (only == null || only(p)) p]);
              if (p != null) await f(p);
            });

        Widget tool(IconData icon, String label, VoidCallback? onTap, {Color? color, bool on = false}) {
          final scheme = Theme.of(c).colorScheme;
          return SizedBox(
            width: 70,
            height: 54,
            child: Material(
              color: on ? scheme.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onTap,
                child: Opacity(
                  opacity: onTap == null ? 0.35 : 1,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(icon, size: 22, color: color),
                    const SizedBox(height: 2),
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                  ]),
                ),
              ),
            ),
          );
        }

        Widget chip(String label, bool selected, VoidCallback onTap) => Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ChoiceChip(
                label: Text(label, style: const TextStyle(fontSize: 12)),
                selected: selected,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) {
                  onTap();
                  setSheet(() {});
                },
              ),
            );

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // colours + organ in one row
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  chip('Light', colorMode.value == 'light', () => _setMode('light')),
                  chip('Dark', colorMode.value == 'dark', () => _setMode('dark')),
                  chip('Sepia', colorMode.value == 'sepia', () => _setMode('sepia')),
                  const SizedBox(width: 10),
                  const Icon(Icons.piano_outlined, size: 18),
                  const SizedBox(width: 4),
                  for (final o in organs) chip(organShort(o.id), currentOrgan.value == o.id, () => _setOrgan(o.id)),
                ]),
              ),
              const SizedBox(height: 4),
              Wrap(alignment: WrapAlignment.center, children: [
                tool(Icons.queue_music, 'Songs', () => run(_songsMenu)),
                tool(Icons.edit_outlined, 'Draw', () => run(_startDrawing)),
                if (!_perf)
                  tool(Icons.auto_stories_outlined, '2 pages', () {
                    _setTwoPages(!twoPages.value);
                    setSheet(() {});
                  }, on: twoPages.value),
                if (!_adhoc) ...[
                  tool(Icons.slideshow_outlined, 'Perform',
                      _hasPerf
                          ? () {
                              _setPerf(!_perf);
                              setSheet(() {});
                            }
                          : null,
                      on: _perf),
                  tool(Icons.dashboard_customize_outlined, 'Layout', () => run(_editPerf)),
                ],
                tool(Icons.tune, 'Reg mark', shown.isEmpty ? null : () => page(_addReg), color: regColor),
                tool(Icons.bookmarks_outlined, 'Regs', () => run(() async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => GeneralRegsScreen(gen: _gen!)));
                      if (mounted) setState(() {});
                    }), color: regColor),
                tool(Icons.ads_click, 'Jump', shown.isEmpty ? null : () => page((p) => _jumpEditor(p.item, on: p)),
                    color: jumpColor),
                tool(Icons.crop_rotate, 'Crop', shown.isEmpty ? null : () => page(_cropPage)),
                tool(Icons.copy_all_outlined, 'Copy pg', shown.isEmpty ? null : () => page(_copyPage)),
                tool(Icons.remove_circle_outline, hasCopy ? 'Del copy' : 'Del page',
                    shown.isEmpty ? null : () => page(_deletePage)),
                if (shown.isNotEmpty && _layouts!.hasLayout(_items[shown.first.item].file))
                  tool(Icons.restart_alt, 'Reset', () => run(() => _resetSheet(shown.first))),
                if (!_adhoc && _items.isNotEmpty && _items[current].hasInk)
                  tool(Icons.save_alt, 'Ink→song', () => run(() => _inkToSong(current))),
                if (_items.isNotEmpty) tool(Icons.playlist_add, '+ List', () => run(() => _addToList(current))),
                if (_adhoc && shown.isNotEmpty)
                  tool(Icons.open_in_new, 'Open in', () => run(() => openPdf(context, _items[shown.first.item].pdf))),
                tool(Icons.close, 'Close', () => run(() => Navigator.of(context).pop())),
              ]),
            ]),
          ),
        );
      }),
    );
    if (mounted) action?.call();
  }

  /// With two pages on screen: which one? (one page: that one, no question)
  Future<_Page?> _pickShown(List<_Page> pages) async {
    if (pages.length <= 1) return pages.firstOrNull;
    return showDialog<_Page>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Which page?'), children: [
        for (final p in pages)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, p),
            child: Text('${p == pages.first ? 'Left' : 'Right'}: ${_items[p.item].title}, page ${p.pageNumber}'),
          ),
      ]),
    );
  }

  /// The list's songs: tap one to go there.
  Future<void> _songsMenu() async {
    final current = _curItem;
    final pick = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
          child: ListView(shrinkWrap: true, children: [
            for (var i = 0; i < _items.length; i++)
              ListTile(
                dense: true,
                selected: i == current,
                leading: CircleAvatar(radius: 13, child: Text('${i + 1}', style: const TextStyle(fontSize: 11))),
                title: Text(_items[i].title),
                trailing: _items[i].hasInk ? const Icon(Icons.draw_outlined, size: 18) : null,
                onTap: () => Navigator.pop(c, i),
              ),
          ]),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    if (_perf) {
      final s = _screenOf(pick, 0);
      s < 0 ? _snack('That song is not in this list any more') : _go(s);
    } else {
      final page = _pages!.indexWhere((p) => p.item == pick);
      if (page >= 0) _go(_viewOf(page));
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    final mode = colorMode.value;
    return PopScope(
      canPop: pages == null || (!_drawing && _view == 0),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_drawing) {
          _stopDrawing();
        } else {
          _go(_view - 1);
        }
      },
      child: Scaffold(
        backgroundColor: pageBackground(mode),
        body: pages == null
            ? const Center(child: CircularProgressIndicator())
            : pages.isEmpty
                ? const Center(child: Text('This list is empty.'))
                : Stack(children: [
                    Positioned.fill(
                      child: SafeArea(
                        child: LayoutBuilder(builder: (c, box) {
                          _viewSize = box.biggest;
                          return Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: _pointerDown,
                            onPointerMove: _pointerMove,
                            onPointerUp: _pointerUp,
                            onPointerCancel: _pointerUp,
                            child: ClipRect(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                transitionBuilder: (child, anim) {
                                  // new page slides in from the side we are moving to,
                                  // the old one slides out the other way
                                  final incoming = child.key == ValueKey(_view);
                                  final side = Offset(incoming ? _dir * 1.0 : -_dir * 1.0, 0);
                                  return SlideTransition(
                                    position: Tween(begin: side, end: Offset.zero).animate(anim),
                                    child: child,
                                  );
                                },
                                child: KeyedSubtree(
                                  key: ValueKey(_view),
                                  child: Transform(
                                    transform: Matrix4.translationValues(_offset.dx, _offset.dy, 0)
                                      ..multiply(Matrix4.diagonal3Values(_scale, _scale, 1)),
                                    child: !_perf
                                        ? _viewWidget(_views[_view], mode)
                                        : _seq[_view].screen != null
                                            ? _perfWidget(_seq[_view].screen!)
                                            : _viewWidget(_seq[_view].pages, mode),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    if (_drawing) _toolbar() else _overlay(),
                    if (_drawing && _tool == 'reading') _readingSwitch(),
                  ]),
      ),
    );
  }

  Widget _viewWidget(List<int> view, String mode) {
    if (!twoPages.value) return _pageWidget(_pages![view.first], mode);
    return Row(children: [
      for (final i in view)
        Expanded(
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: _pageWidget(_pages![i], mode))),
      if (view.length == 1) const Expanded(child: SizedBox()),
    ]);
  }

  Widget _pageWidget(_Page p, String mode) {
    final doc = p.doc;
    if (doc == null) {
      final item = _items[p.item];
      final fg = mode == 'dark' ? Colors.white70 : Colors.black54;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.broken_image_outlined, size: 64, color: fg),
            const SizedBox(height: 12),
            Text(item.title,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, color: fg, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Sheet not on this device:\n${item.file}\n\nRun sync_phone.bat on the PC.',
                textAlign: TextAlign.center, style: TextStyle(color: fg)),
          ]),
        ),
      );
    }
    return _canvas(p.item, doc, p.view, p.pageAspect, '${p.index}');
  }

  Widget _canvas(int i, PdfDocument doc, SheetPage view, double pageAspect, String key) {
    final page = view.page;
    return PageCanvas(
      key: ValueKey('$key-$i-$page-${view.turns}-${view.crop}'),
      doc: doc,
      pageNumber: page,
      aspect: pageAspect,
      turns: view.turns,
      crop: view.crop,
      mode: colorMode.value,
      under: _under(i, page),
      strokes: _peekOwn(i, page),
      drawing: _drawing,
      tool: _tool,
      penColor: _penColor,
      thickness: _thickness,
      renderScale: _renderScale,
      onStroke: (s) => _addStroke(i, page, s),
      onErase: (s) => _eraseStroke(i, page, s),
      onLabelMoved: _labelMoved,
      onLabelTap: (at, size) => _readingTap(i, doc, page, view.turns, at, size),
      marks: _jumpsFor(i, page),
      marksMovable: !_perf,
      onMarkDown: (m) => _jumpHit = (i, m),
      onMarkMoved: () {
        _jumpDragged = true;
        _changed();
      },
    );
  }

  /// A performance screen: its areas, each with a page of a song (fitted or filling).
  Widget _perfWidget(PerfScreen sc) => perfLayout(sc.tree, (k) {
        final c = sc.cells[k];
        if (c == null) return const SizedBox.expand();
        final i = _items.indexWhere((x) => x.id == c.item);
        final doc = i < 0 ? null : _itemDocs[i];
        if (doc == null || c.view.page < 1 || c.view.page > doc.pages.length) return const SizedBox.expand();
        final aspect = _aspectOf(doc, c.view.page);
        return LayoutBuilder(builder: (ctx, box) {
          var view = c.view;
          if (c.fill && box.maxHeight > 0) {
            view = view.copyWith(crop: fillCrop(view.crop, view.shownAspect(aspect), box.maxWidth / box.maxHeight));
          }
          return _canvas(i, doc, view, aspect, 'perf$_view-$k');
        });
      });

  Widget _overlay() {
    final cur = _curItem;
    final item = _items[cur];
    const style = TextStyle(color: Colors.white, fontSize: 13);
    final String counter;
    if (_perf) {
      counter = 'Screen ${_view + 1}/$_count';
    } else {
      final p = _current;
      final last = _pages![_views[_view].last];
      final pageText = last.index == p.index ? '${p.index + 1}' : '${p.index + 1}-${last.index + 1}';
      counter = '${p.item + 1}/${_items.length} · $pageText/${p.count}';
    }
    return Stack(children: [
      // song title + position, shown briefly when a new song starts
      Positioned(
        top: 8,
        left: 0,
        right: 0,
        child: SafeArea(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _showInfo ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                  child: Text('${cur + 1}/${_items.length}  ${item.title}', style: style),
                ),
              ),
            ),
          ),
        ),
      ),
      // pen + menu buttons (bottom left), page counter (bottom right)
      Positioned(
        left: 4,
        bottom: 4,
        child: SafeArea(
          child: Row(children: [
            _faintButton(Icons.edit_outlined, 'Draw', _startDrawing),
            _faintButton(Icons.more_vert, 'Menu', _menu),
          ]),
        ),
      ),
      Positioned(
        right: 8,
        bottom: 8,
        child: SafeArea(
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(10)),
              child: Text(counter, style: style.copyWith(fontSize: 11)),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _faintButton(IconData icon, String tip, VoidCallback onTap) => IconButton(
        tooltip: tip,
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(backgroundColor: Colors.black12, foregroundColor: Colors.black45),
      );

  /// Pinyin / Zhuyin, at the bottom while the reading tool is on.
  Widget _readingSwitch() => Positioned(
        left: 0,
        right: 0,
        bottom: 8,
        child: SafeArea(
          child: Center(
            child: Card(
              elevation: 4,
              color: Colors.white,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final (id, label) in const [('pinyin', '拼 Pinyin'), ('zhuyin', 'ㄅ Zhuyin')])
                  TextButton(
                    onPressed: () {
                      setState(() => readingStyle.value = id);
                      savePrefs();
                    },
                    style: TextButton.styleFrom(
                        foregroundColor: Colors.black87,
                        backgroundColor: readingStyle.value == id ? Colors.black12 : null),
                    child: Text(label),
                  ),
              ]),
            ),
          ),
        ),
      );

  Widget _toolbar() {
    Widget tool(String t, Widget icon, {int? color}) {
      final selected = _tool == t && (color == null || color == _penColor);
      return IconButton(
        isSelected: selected,
        onPressed: () => setState(() {
          _tool = t;
          if (color != null) _penColor = color;
          _readAhead();
        }),
        icon: icon,
        style: IconButton.styleFrom(backgroundColor: selected ? Colors.black12 : null),
      );
    }

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Center(
          child: Card(
            elevation: 4,
            color: Colors.white,
            // smaller buttons so everything fits across an upright tablet; Done never scrolls away
            child: IconButtonTheme(
              data: IconButtonThemeData(
                  style: IconButton.styleFrom(
                      visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final c in pens) tool('pen', Icon(Icons.circle, color: Color(c)), color: c),
                tool('highlight', const Icon(Icons.border_color, color: Color(0xFFF9A825))),
                tool('eraser', const Icon(Icons.cleaning_services_outlined, color: Colors.black87)),
                tool(
                    'reading',
                    Text(readingStyle.value == 'zhuyin' ? 'ㄅ' : '拼',
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: Colors.black87))),
                tool('text', const Icon(Icons.title, color: Colors.black87)),
                const SizedBox(height: 28, child: VerticalDivider()),
                for (var t = 0; t < 3; t++)
                  IconButton(
                    tooltip: const ['Thin', 'Medium', 'Thick'][t],
                    isSelected: _thickness == t,
                    onPressed: () => setState(() => _thickness = t),
                    style: IconButton.styleFrom(backgroundColor: _thickness == t ? Colors.black12 : null),
                    icon: Icon(Icons.circle, size: 6.0 + t * 5, color: Colors.black87),
                  ),
                const SizedBox(height: 28, child: VerticalDivider()),
                IconButton(
                  tooltip: 'Undo',
                  onPressed: _undo.isEmpty
                      ? null
                      : () {
                          _undo.removeLast()();
                          _changed();
                        },
                  icon: const Icon(Icons.undo, color: Colors.black87),
                ),
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: _view > 0 ? () => _go(_view - 1) : null,
                  icon: const Icon(Icons.chevron_left, color: Colors.black87),
                ),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: _view < _count - 1 ? () => _go(_view + 1) : null,
                  icon: const Icon(Icons.chevron_right, color: Colors.black87),
                ),
              ]))),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: FilledButton(onPressed: _stopDrawing, child: const Text('Done')),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
