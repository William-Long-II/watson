import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Key hints in a row, left to right as given. Those that do not all fit
/// are left out whole, the least needed first, so no hint is ever cut
/// short and the ones that matter most stay in view.
class Hints extends MultiChildRenderObjectWidget {
  Hints({super.key, required List<Hint> hints})
    : ranks = [for (final hint in hints) hint.rank],
      super(children: [for (final hint in hints) hint.child]);

  /// Each hint's rank, in the order shown: a lower rank is kept first.
  final List<int> ranks;

  @override
  RenderHints createRenderObject(BuildContext context) => RenderHints(ranks);

  @override
  void updateRenderObject(BuildContext context, RenderHints renderObject) {
    renderObject.ranks = ranks;
  }
}

/// One hint and how much it is needed: rank 0 is kept before rank 1.
class Hint {
  const Hint(this.rank, this.child);

  final int rank;
  final Widget child;
}

class _HintData extends ContainerBoxParentData<RenderBox> {
  bool shown = false;
}

class RenderHints extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _HintData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _HintData> {
  RenderHints(this._ranks);

  List<int> _ranks;
  set ranks(List<int> value) {
    if (listEquals(value, _ranks)) return;
    _ranks = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _HintData) child.parentData = _HintData();
  }

  List<RenderBox> get _children {
    final children = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      children.add(child);
      child = childAfter(child);
    }
    return children;
  }

  @override
  void performLayout() {
    final children = _children;
    final room = constraints.maxWidth;
    for (final child in children) {
      child.layout(
        BoxConstraints(maxHeight: constraints.maxHeight),
        parentUsesSize: true,
      );
    }
    // Most needed first; a hint that does not fit leaves room for a
    // narrower one after it.
    final order = [for (var i = 0; i < children.length; i++) i]
      ..sort((a, b) {
        final byRank = _ranks[a].compareTo(_ranks[b]);
        return byRank != 0 ? byRank : a.compareTo(b);
      });
    final shown = <int>{};
    var used = 0.0;
    for (final i in order) {
      final width = children[i].size.width;
      if (used + width > room) continue;
      used += width;
      shown.add(i);
    }
    final height = constraints.hasBoundedHeight
        ? constraints.maxHeight
        : children.fold(
            0.0,
            (most, c) => c.size.height > most ? c.size.height : most,
          );
    var x = 0.0;
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      final data = child.parentData! as _HintData;
      data.shown = shown.contains(i);
      data.offset = Offset(x, (height - child.size.height) / 2);
      if (data.shown) x += child.size.width;
    }
    size = constraints.constrain(Size(room.isFinite ? room : used, height));
  }

  bool _isShown(RenderObject child) => (child.parentData! as _HintData).shown;

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _children) {
      if (!_isShown(child)) continue;
      final data = child.parentData! as _HintData;
      context.paintChild(child, data.offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in _children.reversed) {
      if (!_isShown(child)) continue;
      final data = child.parentData! as _HintData;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  // A hint left out is not read out either.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final child in _children) {
      if (_isShown(child)) visitor(child);
    }
  }
}
