// Performance mode ("hari H"): a list's saved screens. Each screen is cut into areas by
// dividers (a split tree); each area shows one page of one song of the list, rotated /
// cropped / zoomed its own way, fitted (whole part visible) or filling the area (edges cut).
// Stored inside the list in lists.json:
//
//   "perf": {"screens": [{"t": tree, "c": [cell or null, ...]}]}
//   tree = "x" (one area) | {"d": "row"|"col", "a": 0.5, "l": tree, "r": tree}
//   cell = {"i": item id, "p": page, "r": turns, "c": [l,t,r,b], "f": 1 when filling}
//
// Cells are listed in area order: depth first, left/top part before right/bottom part.
// Drawings are NOT stored here: an area shows the ink of its song's page (list + sheet ink).
import 'dart:ui';

import 'page_layout.dart';

class LayoutNode {
  /// null: one area. 'row': left | right. 'col': top / bottom.
  String? dir;
  double at; // where the divider is (fraction of width / height)
  LayoutNode? a, b;
  LayoutNode.leaf() : at = 0.5;
  LayoutNode.split(this.dir, this.at, this.a, this.b);

  bool get isLeaf => dir == null;
  int get leafCount => isLeaf ? 1 : a!.leafCount + b!.leafCount;

  LayoutNode copy() => isLeaf ? LayoutNode.leaf() : LayoutNode.split(dir, at, a!.copy(), b!.copy());

  dynamic toJson() => isLeaf ? 'x' : {'d': dir, 'a': (at * 1000).round() / 1000, 'l': a!.toJson(), 'r': b!.toJson()};
  static LayoutNode fromJson(dynamic j) {
    if (j is Map && (j['d'] == 'row' || j['d'] == 'col')) {
      return LayoutNode.split(
          j['d'] as String, ((j['a'] as num?) ?? 0.5).toDouble().clamp(0.1, 0.9), fromJson(j['l']), fromJson(j['r']));
    }
    return LayoutNode.leaf();
  }

  /// Leaves in area order.
  List<LayoutNode> leaves() => isLeaf ? [this] : [...a!.leaves(), ...b!.leaves()];
}

class Cell {
  final String item; // SetItem id
  final SheetPage view; // page + rotation + crop (zoom) for this area
  final bool fill; // fill the area (cut edges) instead of fitting the whole part
  const Cell(this.item, this.view, {this.fill = false});

  Cell copyWith({SheetPage? view, bool? fill}) => Cell(item, view ?? this.view, fill: fill ?? this.fill);

  Map<String, dynamic> toJson() => {'i': item, ...view.toJson(), if (fill) 'f': 1};
  static Cell? fromJson(dynamic j) {
    if (j is! Map) return null;
    try {
      final m = Map<String, dynamic>.from(j);
      return Cell('${m['i']}', SheetPage.fromJson(m), fill: m['f'] == 1 || m['f'] == true);
    } catch (_) {
      return null;
    }
  }
}

class PerfScreen {
  LayoutNode tree;
  List<Cell?> cells; // one per area, in area order
  PerfScreen(this.tree, this.cells);
  PerfScreen.of(LayoutNode tree) : this(tree, List.filled(tree.leafCount, null, growable: true));

  PerfScreen copy() => PerfScreen(tree.copy(), List.of(cells));

  /// Cut area [k] in two; the new (empty) area is right of / below it.
  void split(int k, String dir) {
    final leaf = tree.leaves()[k];
    leaf
      ..dir = dir
      ..at = 0.5
      ..a = LayoutNode.leaf()
      ..b = LayoutNode.leaf();
    cells.insert(k + 1, null);
  }

  /// Remove area [k]: its neighbour takes its place.
  void remove(int k) {
    if (tree.isLeaf) return;
    final leaf = tree.leaves()[k];
    LayoutNode? parentOf(LayoutNode n) {
      if (n.isLeaf) return null;
      if (identical(n.a, leaf) || identical(n.b, leaf)) return n;
      return parentOf(n.a!) ?? parentOf(n.b!);
    }

    final parent = parentOf(tree)!;
    final keep = identical(parent.a, leaf) ? parent.b! : parent.a!;
    parent
      ..dir = keep.dir
      ..at = keep.at
      ..a = keep.a
      ..b = keep.b;
    cells.removeAt(k);
  }

  Map<String, dynamic> toJson() => {'t': tree.toJson(), 'c': [for (final c in cells) c?.toJson()]};
  static PerfScreen fromJson(Map<String, dynamic> j) {
    final tree = LayoutNode.fromJson(j['t']);
    final raw = (j['c'] as List?) ?? const [];
    final n = tree.leafCount;
    return PerfScreen(tree, [for (var i = 0; i < n; i++) i < raw.length ? Cell.fromJson(raw[i]) : null]);
  }
}

class Performance {
  final List<PerfScreen> screens;
  Performance(this.screens);

  Map<String, dynamic> toJson() => {'screens': [for (final s in screens) s.toJson()]};
  static Performance fromJson(Map<String, dynamic> j) => Performance([
        for (final s in (j['screens'] as List? ?? const []))
          if (s is Map) PerfScreen.fromJson(Map<String, dynamic>.from(s))
      ]);
}

// ---------------------------------------------------------------- ready-made layouts

LayoutNode _l() => LayoutNode.leaf();
LayoutNode _row(double at, LayoutNode a, LayoutNode b) => LayoutNode.split('row', at, a, b);
LayoutNode _col(double at, LayoutNode a, LayoutNode b) => LayoutNode.split('col', at, a, b);
LayoutNode _rows(int n) => n == 1 ? _l() : _col(1 / n, _l(), _rows(n - 1));
LayoutNode _cols(int n) => n == 1 ? _l() : _row(1 / n, _l(), _cols(n - 1));

/// name -> layout. Area order = reading order.
final Map<String, LayoutNode Function()> layoutPresets = {
  'Full page': _l,
  '2 side by side': () => _cols(2),
  '2 top / bottom': () => _rows(2),
  '3 columns': () => _cols(3),
  '3 rows': () => _rows(3),
  'Full left + 2 right': () => _row(0.5, _l(), _rows(2)),
  '2 left + full right': () => _row(0.5, _rows(2), _l()),
  'Full top + 2 below': () => _col(0.5, _l(), _cols(2)),
  '4 tiles': () => _col(0.5, _cols(2), _cols(2)),
  '4 columns': () => _cols(4),
  '4 rows': () => _rows(4),
  '3 rows left + full right': () => _row(0.5, _rows(3), _l()),
  'Full left + 3 rows right': () => _row(0.5, _l(), _rows(3)),
};

/// Puts [pages] (one song's shown pages) into the empty-or-not areas of [screens], starting
/// at screen [s], area [k]; when the screens run out, more screens with the same layout are
/// inserted after the last one used. Returns the index of the last screen used.
int flowPages(List<PerfScreen> screens, int s, int k, String item, List<SheetPage> pages, {bool fill = false}) {
  var si = s, ki = k;
  for (final v in pages) {
    if (ki >= screens[si].cells.length) {
      final layout = screens[si].tree.copy();
      si++;
      if (si >= screens.length || !_isEmpty(screens[si])) screens.insert(si, PerfScreen.of(layout));
      ki = 0;
    }
    screens[si].cells[ki] = Cell(item, v, fill: fill);
    ki++;
  }
  return si;
}

bool _isEmpty(PerfScreen s) => s.cells.every((c) => c == null);

/// A crop of [view] (shown aspect [shown]) cut down to the aspect [target] of an area, so the
/// page fills it: centred left-right, kept at the top (where the music starts).
Rect fillCrop(Rect crop, double shown, double target) {
  if (shown <= 0 || target <= 0) return crop;
  if (shown > target) {
    final w = crop.width * target / shown;
    final l = crop.left + (crop.width - w) / 2;
    return Rect.fromLTWH(l, crop.top, w, crop.height);
  }
  final h = crop.height * shown / target;
  return Rect.fromLTWH(crop.left, crop.top, crop.width, h);
}
