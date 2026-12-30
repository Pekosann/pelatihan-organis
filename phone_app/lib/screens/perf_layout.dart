// Draws a performance screen's split tree: each area gets [leaf](area index).
// With [onChanged] the dividers can be dragged (performance editor); without, they are fixed
// (performance mode in the viewer).
import 'package:material_ui/material_ui.dart';

import '../performance.dart';

Widget perfLayout(LayoutNode tree, Widget Function(int k) leaf,
        {VoidCallback? onChanged, VoidCallback? onDragStart, double gap = 2}) =>
    _node(tree, 0, leaf, onChanged, onDragStart, gap);

Widget _node(LayoutNode n, int start, Widget Function(int) leaf, VoidCallback? onChanged, VoidCallback? onDragStart,
    double gap) {
  if (n.isLeaf) return leaf(start);
  final row = n.dir == 'row';
  final a = _node(n.a!, start, leaf, onChanged, onDragStart, gap);
  final b = _node(n.b!, start + n.a!.leafCount, leaf, onChanged, onDragStart, gap);
  return LayoutBuilder(builder: (c, box) {
    final total = row ? box.maxWidth : box.maxHeight;
    final cut = total * n.at;
    final children = <Widget>[
      Positioned(
        left: 0,
        top: 0,
        width: row ? cut - gap / 2 : box.maxWidth,
        height: row ? box.maxHeight : cut - gap / 2,
        child: a,
      ),
      Positioned(
        left: row ? cut + gap / 2 : 0,
        top: row ? 0 : cut + gap / 2,
        width: row ? total - cut - gap / 2 : box.maxWidth,
        height: row ? box.maxHeight : total - cut - gap / 2,
        child: b,
      ),
    ];
    if (onChanged != null) {
      const grip = 28.0;
      children.add(Positioned(
        left: row ? cut - grip / 2 : 0,
        top: row ? 0 : cut - grip / 2,
        width: row ? grip : box.maxWidth,
        height: row ? box.maxHeight : grip,
        child: _Divider(row: row, onStart: onDragStart, onDrag: (d) {
          n.at = (n.at + d / total).clamp(0.1, 0.9);
          onChanged();
        }),
      ));
    }
    return Stack(children: children);
  });
}

class _Divider extends StatelessWidget {
  final bool row;
  final VoidCallback? onStart;
  final void Function(double) onDrag;
  const _Divider({required this.row, required this.onDrag, this.onStart});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: row ? (_) => onStart?.call() : null,
      onVerticalDragStart: row ? null : (_) => onStart?.call(),
      onHorizontalDragUpdate: row ? (d) => onDrag(d.delta.dx) : null,
      onVerticalDragUpdate: row ? null : (d) => onDrag(d.delta.dy),
      child: Center(
        child: Container(
          width: row ? 6 : 44,
          height: row ? 44 : 6,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
      ),
    );
  }
}
