// A list row that can be swiped left / right (like Dismissible), but only when the finger
// moves clearly sideways: at least [minAngle] degrees from the vertical axis (default 70°).
// Anything steeper is left to the list's vertical scrolling.
//   confirm(dir)  -> true: the row slides out and onSwiped(dir) is called (parent removes it)
//                    false: the row slides back (e.g. star toggled, or "Delete?" cancelled)
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

enum SwipeDir { right, left }

class SwipeTile extends StatefulWidget {
  final Widget child;
  final Widget? rightBackground; // shown when swiping to the right
  final Widget? leftBackground; // shown when swiping to the left
  final Future<bool> Function(SwipeDir dir) confirm;
  final void Function(SwipeDir dir)? onSwiped;
  final double minAngle;
  const SwipeTile({
    super.key,
    required this.child,
    this.rightBackground,
    this.leftBackground,
    required this.confirm,
    this.onSwiped,
    this.minAngle = 70,
  });

  @override
  State<SwipeTile> createState() => _SwipeTileState();
}

class _SwipeTileState extends State<SwipeTile> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, lowerBound: -1, upperBound: 1, value: 0);
  double _width = 1;
  bool _busy = false;

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  bool _allowed(double v) => v > 0 ? widget.rightBackground != null : widget.leftBackground != null;

  void _update(DragUpdateDetails d) {
    if (_busy) return;
    final v = (_anim.value + d.primaryDelta! / _width).clamp(-1.0, 1.0);
    if (v != 0 && !_allowed(v)) {
      _anim.value = 0;
      return;
    }
    _anim.value = v;
  }

  Future<void> _end(DragEndDetails d) async {
    if (_busy) return;
    final v = _anim.value;
    final fling = d.primaryVelocity ?? 0;
    final far = v.abs() > 0.4 || (fling.abs() > 1200 && fling.sign == v.sign && v.abs() > 0.1);
    if (!far || v == 0) {
      _anim.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      return;
    }
    final dir = v > 0 ? SwipeDir.right : SwipeDir.left;
    _busy = true;
    final ok = await widget.confirm(dir);
    if (!mounted) return;
    if (ok) {
      await _anim.animateTo(v > 0 ? 1 : -1, duration: const Duration(milliseconds: 180), curve: Curves.easeIn);
      if (!mounted) return;
      widget.onSwiped?.call(dir);
      // normally the parent removes this row now; if it stays, bring it back
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) _anim.value = 0;
      });
    } else {
      await _anim.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
    _busy = false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (c, box) {
      _width = box.maxWidth.isFinite && box.maxWidth > 0 ? box.maxWidth : 1;
      return RawGestureDetector(
        gestures: {
          _SidewaysDrag: GestureRecognizerFactoryWithHandlers<_SidewaysDrag>(
            () => _SidewaysDrag(widget.minAngle),
            (r) => r
              ..onUpdate = _update
              ..onEnd = _end
              ..onCancel = () => _anim.animateTo(0, duration: const Duration(milliseconds: 200)),
          ),
        },
        child: AnimatedBuilder(
          animation: _anim,
          child: widget.child,
          builder: (c, child) {
            final v = _anim.value;
            final bg = v > 0 ? widget.rightBackground : (v < 0 ? widget.leftBackground : null);
            return ClipRect(
              child: Stack(children: [
                if (bg != null) Positioned.fill(child: bg),
                Transform.translate(offset: Offset(v * _width, 0), child: child),
              ]),
            );
          },
        ),
      );
    });
  }
}

/// Horizontal drag that only wins when the movement since the finger went down is at least
/// [minAngle] degrees away from vertical (|dx| >= |dy| * tan(minAngle)).
class _SidewaysDrag extends HorizontalDragGestureRecognizer {
  final double ratio;
  _SidewaysDrag(double minAngle) : ratio = math.tan(minAngle * math.pi / 180);

  final _start = <int, Offset>{};
  Offset _delta = Offset.zero;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _start[event.pointer] = event.position;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    final s = _start[event.pointer];
    if (event is PointerMoveEvent && s != null) _delta = event.position - s;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? deviceTouchSlop) =>
      super.hasSufficientGlobalDistanceToAccept(kind, deviceTouchSlop) &&
      _delta.dx.abs() >= _delta.dy.abs() * ratio;

  @override
  void didStopTrackingLastPointer(int pointer) {
    _start.clear();
    _delta = Offset.zero;
    super.didStopTrackingLastPointer(pointer);
  }
}
