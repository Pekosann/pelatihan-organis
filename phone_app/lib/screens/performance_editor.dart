// Performance setup for one list: the screens shown in performance mode ("hari H").
//   tap an area                -> select it
//   drag a blue divider        -> resize the areas
//   Page                       -> which song + page goes in the area; "continue" fills the
//                                 next areas with the following pages and adds screens
//   Zoom / crop                -> the part of the page this area shows (also rotate)
//   Fit / Fill                 -> whole part visible, or fill the area (edges cut)
//   Split │ / Split ─ / Remove -> cut the area in two / merge it into its neighbour
//   Layout (top bar)           -> ready-made layouts for this screen, or build every screen
//                                 from the whole list with one layout
//   two fingers in an area     -> zoom that page in / out; one finger drag -> move it
//   Undo (top bar)             -> step back (up to 60 changes)
// Saved in lists.json when leaving. Drawings are shown but not edited here.
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../page_layout.dart';
import '../performance.dart';
import '../setlists.dart';
import '../sheet_marks.dart';
import 'crop_editor.dart';
import 'page_canvas.dart';
import 'perf_layout.dart';

Future<void> showPerformanceEditor(
  BuildContext context, {
  required SetList list,
  required List<SetList> all,
  required List<PdfDocument?> docs,
  required PageLayouts layouts,
  required SheetMarks marks,
  required Size screen,
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => _PerfEditor(list: list, all: all, docs: docs, layouts: layouts, marks: marks, screen: screen),
  ),
);

class _PerfEditor extends StatefulWidget {
  final SetList list;
  final List<SetList> all;
  final List<PdfDocument?> docs; // parallel to list.items
  final PageLayouts layouts;
  final SheetMarks marks;
  final Size screen; // the viewer's page area: the preview has its shape
  const _PerfEditor({
    required this.list,
    required this.all,
    required this.docs,
    required this.layouts,
    required this.marks,
    required this.screen,
  });

  @override
  State<_PerfEditor> createState() => _PerfEditorState();
}

class _PerfEditorState extends State<_PerfEditor> {
  late List<PerfScreen> _screens;
  int _s = 0; // current screen
  int _k = 0; // selected area
  final _undo = <(List<PerfScreen>, int, int)>[];

  // pinch / drag inside an area
  Rect? _crop0; // the area's crop when the gesture started
  Offset _focal0 = Offset.zero; // where the fingers started (fraction of the area)

  List<SetItem> get _items => widget.list.items;
  PerfScreen get _cur => _screens[_s];
  Cell? get _cell => _k < _cur.cells.length ? _cur.cells[_k] : null;

  @override
  void initState() {
    super.initState();
    _screens = [for (final s in widget.list.perf?.screens ?? const <PerfScreen>[]) s.copy()];
    if (_screens.isEmpty) _screens.add(PerfScreen.of(LayoutNode.leaf()));
  }

  Future<void> _save() async {
    final keep = _screens.where((s) => s.cells.any((c) => c != null)).toList();
    widget.list.perf = keep.isEmpty ? null : Performance(keep);
    if (keep.isEmpty) widget.list.perfOn = false;
    await saveLists(widget.all);
  }

  /// Remember the current state, before a change (for Undo).
  void _snap() {
    _undo.add(([for (final s in _screens) s.copy()], _s, _k));
    if (_undo.length > 60) _undo.removeAt(0);
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final (screens, s, k) = _undo.removeLast();
    setState(() {
      _screens = screens;
      _s = s.clamp(0, _screens.length - 1);
      _k = k.clamp(0, _cur.cells.length - 1);
    });
  }

  int _itemIndex(String id) => _items.indexWhere((i) => i.id == id);

  List<SheetPage> _viewsOf(int i) {
    final doc = widget.docs[i];
    if (doc == null) return const [];
    return widget.layouts.viewsOf(_items[i].file, doc.pages.length);
  }

  static double _aspectOf(PdfDocument doc, int page) {
    final pg = doc.pages[page - 1];
    return pg.height > 0 && pg.width > 0 ? pg.width / pg.height : 210 / 297;
  }

  // ---------------------------------------------------------------- area actions

  Future<void> _pickPage() async {
    final r = await showModalBottomSheet<(int, int, bool)>(
      context: context,
      isScrollControlled: true,
      builder: (c) => _PagePicker(
        items: _items,
        viewsOf: _viewsOf,
        start: _cell == null ? 0 : _itemIndex(_cell!.item).clamp(0, _items.length - 1),
      ),
    );
    if (r == null) return;
    final (i, v, cont) = r;
    final views = _viewsOf(i);
    if (views.isEmpty) return;
    _snap();
    setState(() {
      final fill = _cell?.fill ?? false;
      if (cont) {
        flowPages(_screens, _s, _k, _items[i].id, views.sublist(v), fill: fill);
      } else {
        _cur.cells[_k] = Cell(_items[i].id, views[v], fill: fill);
      }
    });
  }

  Future<void> _zoom() async {
    final c = _cell;
    if (c == null) return;
    final i = _itemIndex(c.item);
    final doc = i < 0 ? null : widget.docs[i];
    if (doc == null || c.view.page > doc.pages.length) return;
    final r = await showCropEditor(
      context,
      page: PdfPageView(
        document: doc,
        pageNumber: c.view.page,
        decoration: const BoxDecoration(color: Colors.white),
      ),
      aspect: _aspectOf(doc, c.view.page),
      turns: c.view.turns,
      crop: c.view.crop,
      title: 'This area: ${_items[i].title}, page ${c.view.page}',
    );
    if (r == null || !mounted) return;
    _snap();
    setState(() => _cur.cells[_k] = c.copyWith(view: SheetPage(c.view.page, r.turns, r.crop)));
  }

  void _split(String dir) {
    _snap();
    setState(() => _cur.split(_k, dir));
  }

  void _removeArea() => setState(() {
    _snap();
    _cur.remove(_k);
    _k = _k.clamp(0, _cur.cells.length - 1);
  });

  // ---------------------------------------------------------------- layouts

  Future<void> _layoutMenu() async {
    final r = await showModalBottomSheet<(String, bool, bool)>(
      context: context,
      isScrollControlled: true,
      builder: (c) => _LayoutPicker(aspect: widget.screen.aspectRatio),
    );
    if (r == null) return;
    final (name, wholeList, perSong) = r;
    final make = layoutPresets[name]!;
    _snap();
    setState(() {
      if (!wholeList) {
        // new layout for this screen, keep its pages in order
        // (pages that no longer fit go to new screens right after it)
        var rest = _cur.cells.whereType<Cell>().toList();
        var at = _s;
        var first = true;
        do {
          final s = PerfScreen.of(make());
          final n = s.cells.length < rest.length ? s.cells.length : rest.length;
          for (var k = 0; k < n; k++) {
            s.cells[k] = rest[k];
          }
          rest = rest.sublist(n);
          if (first) {
            _screens[at] = s;
            first = false;
          } else {
            _screens.insert(++at, s);
          }
        } while (rest.isNotEmpty);
        _k = 0;
        return;
      }
      // every song of the list, in order
      final screens = <PerfScreen>[];
      for (var i = 0; i < _items.length; i++) {
        final views = _viewsOf(i);
        if (views.isEmpty) continue;
        if (screens.isEmpty || perSong) screens.add(PerfScreen.of(make()));
        final last = screens.length - 1;
        final free = screens[last].cells.indexOf(null);
        flowPages(screens, last, free < 0 ? screens[last].cells.length : free, _items[i].id, views);
      }
      if (screens.isNotEmpty) {
        _screens = screens;
        _s = 0;
        _k = 0;
      }
    });
  }

  // ---------------------------------------------------------------- screens

  void _addScreen() => setState(() {
    _snap();
    _screens.insert(_s + 1, PerfScreen.of(_cur.tree.copy()));
    _s++;
    _k = 0;
  });

  void _duplicateScreen() => setState(() {
    _snap();
    _screens.insert(_s + 1, _cur.copy());
    _s++;
  });

  Future<void> _deleteScreen() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete screen ${_s + 1}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    _snap();
    setState(() {
      _screens.removeAt(_s);
      if (_screens.isEmpty) _screens.add(PerfScreen.of(LayoutNode.leaf()));
      _s = _s.clamp(0, _screens.length - 1);
      _k = 0;
    });
  }

  void _moveScreen(int d) {
    final t = _s + d;
    if (t < 0 || t >= _screens.length) return;
    _snap();
    setState(() {
      final s = _screens.removeAt(_s);
      _screens.insert(t, s);
      _s = t;
    });
  }

  // ---------------------------------------------------------------- build

  Widget _area(int k) {
    final c = _cur.cells[k];
    final selected = k == _k;
    final scheme = Theme.of(context).colorScheme;
    Widget content;
    final i = c == null ? -1 : _itemIndex(c.item);
    final doc = i < 0 ? null : widget.docs[i];
    if (c == null || doc == null || c.view.page > doc.pages.length) {
      content = Center(
        child: Text(
          c == null ? 'Empty\n(tap, then Page)' : 'Song not in the list\nany more',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade600),
        ),
      );
    } else {
      final aspect = _aspectOf(doc, c.view.page);
      content = LayoutBuilder(
        builder: (ctx, box) {
          var crop = c.view.crop;
          if (c.fill && box.maxHeight > 0) {
            crop = fillCrop(crop, c.view.shownAspect(aspect), box.maxWidth / box.maxHeight);
          }
          final item = _items[i];
          return IgnorePointer(
            child: PageCanvas(
              key: ValueKey('$k-${c.item}-${c.view.page}-${c.view.turns}'),
              doc: doc,
              pageNumber: c.view.page,
              aspect: aspect,
              turns: c.view.turns,
              crop: crop,
              mode: 'light',
              under: widget.marks.peekInk(item.file, c.view.page),
              strokes: item.ink[c.view.page] ?? const [],
              onStroke: (_) {},
              onErase: (_) {},
            ),
          );
        },
      );
    }
    return LayoutBuilder(
      builder: (ctx, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _k = k),
        onScaleStart: (d) {
          final cell = _cur.cells[k];
          if (cell == null) return;
          _snap();
          _k = k;
          _crop0 = cell.view.crop;
          _focal0 = Offset(d.localFocalPoint.dx / box.maxWidth, d.localFocalPoint.dy / box.maxHeight);
        },
        onScaleUpdate: (d) {
          final cell = _cur.cells[k];
          final c0 = _crop0;
          if (cell == null || c0 == null) return;
          // the page point that was under the fingers stays under them; two fingers zoom
          final f = Offset(d.localFocalPoint.dx / box.maxWidth, d.localFocalPoint.dy / box.maxHeight);
          final maxF = 1 / (c0.width > c0.height ? c0.width : c0.height);
          final minF = 0.06 / (c0.width < c0.height ? c0.width : c0.height);
          final z = (1 / d.scale).clamp(minF, maxF);
          final w = c0.width * z, h = c0.height * z;
          final px = c0.left + _focal0.dx * c0.width, py = c0.top + _focal0.dy * c0.height;
          final l = (px - f.dx * w).clamp(0.0, 1 - w), t = (py - f.dy * h).clamp(0.0, 1 - h);
          setState(() => _cur.cells[k] = cell.copyWith(view: cell.view.copyWith(crop: Rect.fromLTWH(l, t, w, h))));
        },
        onScaleEnd: (_) => _crop0 = null,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: selected ? scheme.primary : Colors.grey.shade400, width: selected ? 3 : 1),
          ),
          child: Stack(
            children: [
              Positioned.fill(child: content),
              if (c != null && i >= 0)
                Positioned(
                  left: 2,
                  top: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    color: Colors.black54,
                    child: Text(
                      '${i + 1}. ${_items[i].title} · p${c.view.page}${c.fill ? ' · fill' : ''}',
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cell = _cell;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _save();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Performance: ${widget.list.name}', overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(tooltip: 'Undo', onPressed: _undo.isEmpty ? null : _undoLast, icon: const Icon(Icons.undo)),
            TextButton.icon(
              onPressed: _layoutMenu,
              icon: const Icon(Icons.dashboard_outlined),
              label: const Text('Layout'),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: widget.screen.aspectRatio,
                    child: Container(
                      color: Colors.grey.shade300,
                      child: perfLayout(_cur.tree, _area, onChanged: () => setState(() {}), onDragStart: _snap),
                    ),
                  ),
                ),
              ),
            ),
            // area tools
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: _pickPage,
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Page'),
                ),
                TextButton.icon(
                  onPressed: cell == null ? null : _zoom,
                  icon: const Icon(Icons.crop_rotate),
                  label: const Text('Zoom / crop'),
                ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Fit')),
                    ButtonSegment(value: true, label: Text('Fill')),
                  ],
                  selected: {cell?.fill ?? false},
                  onSelectionChanged: cell == null
                      ? null
                      : (v) {
                          _snap();
                          setState(() => _cur.cells[_k] = cell.copyWith(fill: v.first));
                        },
                ),
                IconButton(
                  tooltip: 'Split left | right',
                  onPressed: () => _split('row'),
                  icon: const Icon(Icons.vertical_split_outlined),
                ),
                IconButton(
                  tooltip: 'Split top / bottom',
                  onPressed: () => _split('col'),
                  icon: const Icon(Icons.horizontal_split_outlined),
                ),
                IconButton(
                  tooltip: 'Remove this area',
                  onPressed: _cur.tree.isLeaf ? null : _removeArea,
                  icon: const Icon(Icons.close_fullscreen),
                ),
                IconButton(
                  tooltip: 'Empty this area',
                  onPressed: cell == null
                      ? null
                      : () {
                          _snap();
                          setState(() => _cur.cells[_k] = null);
                        },
                  icon: const Icon(Icons.layers_clear_outlined),
                ),
              ],
            ),
            const Divider(height: 1),
            // screens
            SafeArea(
              top: false,
              child: SizedBox(
                height: 56,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Move screen left',
                      onPressed: _s > 0 ? () => _moveScreen(-1) : null,
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (var s = 0; s < _screens.length; s++)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                              child: ChoiceChip(
                                label: Text('${s + 1}'),
                                selected: s == _s,
                                onSelected: (_) => setState(() {
                                  _s = s;
                                  _k = 0;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Move screen right',
                      onPressed: _s < _screens.length - 1 ? () => _moveScreen(1) : null,
                      icon: const Icon(Icons.arrow_forward),
                    ),
                    IconButton(
                      tooltip: 'New screen (same layout)',
                      onPressed: _addScreen,
                      icon: const Icon(Icons.add_box_outlined),
                    ),
                    IconButton(
                      tooltip: 'Duplicate screen',
                      onPressed: _duplicateScreen,
                      icon: const Icon(Icons.copy_all_outlined),
                    ),
                    IconButton(
                      tooltip: 'Delete screen',
                      onPressed: _deleteScreen,
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Song + page for an area. Returns (item index, view index, continue into next areas).
class _PagePicker extends StatefulWidget {
  final List<SetItem> items;
  final List<SheetPage> Function(int) viewsOf;
  final int start;
  const _PagePicker({required this.items, required this.viewsOf, required this.start});

  @override
  State<_PagePicker> createState() => _PagePickerState();
}

class _PagePickerState extends State<_PagePicker> {
  int? _song; // step 2 once a song is tapped
  bool _cont = true;

  void _tapSong(int i) {
    final views = widget.viewsOf(i);
    if (views.length == 1) {
      Navigator.pop(context, (i, 0, false)); // one page: nothing to choose
    } else {
      setState(() => _song = i);
    }
  }

  String _label(List<SheetPage> views, int v) {
    final same = views.where((x) => x.page == views[v].page).length;
    if (same == 1) return '${views[v].page}';
    final nth = views.sublist(0, v + 1).where((x) => x.page == views[v].page).length;
    return '${views[v].page} (${String.fromCharCode(96 + nth)})'; // 1 (a), 1 (b): copies of a page
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.85;
    final song = _song;
    if (song == null) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text('Which song? (tap it)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (var i = 0; i < widget.items.length; i++)
                      ListTile(
                        selected: i == widget.start,
                        leading: CircleAvatar(
                          radius: 14,
                          child: Text('${i + 1}', style: const TextStyle(fontSize: 11)),
                        ),
                        title: Text(widget.items[i].title),
                        trailing: widget.viewsOf(i).isEmpty
                            ? const Text('not on device', style: TextStyle(fontSize: 11))
                            : Text('${widget.viewsOf(i).length} p.', style: const TextStyle(fontSize: 12)),
                        enabled: widget.viewsOf(i).isNotEmpty,
                        onTap: () => _tapSong(i),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    final views = widget.viewsOf(song);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                leading: IconButton(
                  tooltip: 'Back to the songs',
                  onPressed: () => setState(() => _song = null),
                  icon: const Icon(Icons.arrow_back),
                ),
                title: Text(
                  '${song + 1}. ${widget.items[song].title}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text('Tap the page for this area'),
              ),
              SwitchListTile(
                title: const Text('Continue the song in the next areas'),
                subtitle: const Text('The following pages go into the next areas; screens are added when needed'),
                value: _cont,
                onChanged: (v) => setState(() => _cont = v),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (var v = 0; v < views.length; v++)
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                        onPressed: () => Navigator.pop(context, (song, v, _cont)),
                        child: Text('Page ${_label(views, v)}'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A ready-made layout, for this screen or for the whole list. Returns (name, whole list, per song).
class _LayoutPicker extends StatefulWidget {
  final double aspect;
  const _LayoutPicker({required this.aspect});

  @override
  State<_LayoutPicker> createState() => _LayoutPickerState();
}

class _LayoutPickerState extends State<_LayoutPicker> {
  bool _whole = false, _perSong = true;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('This screen')),
                ButtonSegment(value: true, label: Text('Whole list')),
              ],
              selected: {_whole},
              onSelectionChanged: (v) => setState(() => _whole = v.first),
            ),
            if (_whole)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Each song starts on a new screen'),
                subtitle: const Text('Replaces all screens of this list'),
                value: _perSong,
                onChanged: (v) => setState(() => _perSong = v),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final e in layoutPresets.entries)
                  InkWell(
                    onTap: () => Navigator.pop(context, (e.key, _whole, _perSong)),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 64,
                          child: AspectRatio(
                            aspectRatio: widget.aspect,
                            child: Container(
                              color: scheme.outlineVariant,
                              padding: const EdgeInsets.all(2),
                              child: perfLayout(
                                e.value(),
                                (k) => Container(
                                  color: scheme.surface,
                                  alignment: Alignment.center,
                                  child: Text('${k + 1}', style: const TextStyle(fontSize: 10)),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        SizedBox(
                          width: 96,
                          child: Text(e.key, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
