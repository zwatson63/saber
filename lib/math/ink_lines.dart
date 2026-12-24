import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/math/selection_geometry.dart';

/// Finds equals signs and the maths beside them, using only where strokes are.
/// This is quick, so the slow handwriting model only runs when it's needed.
class InkLines {
  new(Iterable<Stroke> strokes)
    : _ink = [
        for (final stroke in strokes)
          if (stroke.toolId != .highlighter && !stroke.isEmpty && !stroke.isShape)
            _Ink(stroke, stroke.lowQualityPath.getBounds()),
      ];

  final List<_Ink> _ink;

  late final List<EqualsSign> equalsSigns = [
    for (int i = 0; i + 1 < _ink.length; i++)
      if (_isEqualsSign(_ink[i].bounds, _ink[i + 1].bounds))
        EqualsSign._(i, _ink[i], _ink[i + 1]),
  ];

  static bool _isEqualsSign(Rect a, Rect b) {
    bool isFlat(Rect r) => r.width > 4 && r.height < r.width * 0.45;
    if (!isFlat(a) || !isFlat(b)) return false;
    final longer = max(a.width, b.width), shorter = min(a.width, b.width);
    if (shorter < longer * 0.5) return false;
    final overlap = min(a.right, b.right) - max(a.left, b.left);
    if (overlap < shorter * 0.6) return false;
    final gap = (a.center.dy - b.center.dy).abs();
    return gap > longer * 0.12 && gap < longer;
  }

  /// The usual height of the writing around [sign].
  double _writingSize(EqualsSign sign) {
    final width = sign.bounds.width;
    final sizes = [
      for (final ink in _ink)
        if (!sign.contains(ink.stroke) &&
            (ink.bounds.center.dy - sign.bounds.center.dy).abs() < width * 3 &&
            _gap(ink.bounds, sign.bounds) < width * 12)
          max(ink.bounds.height, ink.bounds.width / 2),
    ]..sort();
    if (sizes.isEmpty) return width;
    // Operators and dots are small, so the middle one would be too low
    return sizes[(sizes.length * 0.75).floor()].clamp(width * 0.5, width * 3);
  }

  static double _gap(Rect a, Rect b) =>
      max(0, max(a.left - b.right, b.left - a.right));
  static double _verticalGap(Rect a, Rect b) =>
      max(0, max(a.top - b.bottom, b.top - a.bottom));

  double sizeAt(EqualsSign sign) => _writingSize(sign);

  /// The usual height of [strokes].
  static double sizeOfStrokes(Iterable<Stroke> strokes) {
    final sizes = [
      for (final stroke in strokes)
        () {
          final bounds = stroke.lowQualityPath.getBounds();
          return max(bounds.height, bounds.width / 2);
        }(),
    ]..sort();
    if (sizes.isEmpty) return 30;
    return max(8, sizes[(sizes.length * 0.75).floor()]);
  }

  /// The strokes to the left of [sign] that belong to it, in drawing order.
  List<Stroke> before(EqualsSign sign) => _grow(sign, toLeft: true);

  /// The strokes to the right of [sign] that belong to it, in drawing order.
  List<Stroke> after(EqualsSign sign) => _grow(sign, toLeft: false);

  List<Stroke> _grow(EqualsSign sign, {required bool toLeft}) {
    final size = _writingSize(sign);
    final center = sign.bounds.center;
    var area = Rect.fromLTRB(
      sign.bounds.left,
      center.dy - size * 0.7,
      sign.bounds.right,
      center.dy + size * 0.7,
    );
    final found = <int>{};
    bool isOnSide(Rect r) =>
        toLeft ? r.center.dx < sign.bounds.left : r.center.dx > sign.bounds.right;
    void add(int i) {
      found.add(i);
      area = area.expandToInclude(_ink[i].bounds);
    }

    // What was written just before the equals sign is probably part of it,
    // so be generous about its position. This finds tall fractions.
    if (toLeft) {
      int skipped = 0;
      for (int i = sign._index - 1; i >= 0; i--) {
        final bounds = _ink[i].bounds;
        if (!isOnSide(bounds) ||
            _gap(bounds, area) > size * 2.2 ||
            _verticalGap(bounds, area) > size * 0.35) {
          if (++skipped > 2) break;
          continue;
        }
        skipped = 0;
        add(i);
      }
    }

    // Anything else has to be clearly on the same line.
    bool isGrowing = true;
    while (isGrowing) {
      isGrowing = false;
      for (int i = 0; i < _ink.length; i++) {
        final bounds = _ink[i].bounds;
        if (found.contains(i) ||
            sign.contains(_ink[i].stroke) ||
            !isOnSide(bounds) ||
            bounds.center.dy < area.top ||
            bounds.center.dy > area.bottom ||
            _gap(bounds, area) > size * 1.5) {
          continue;
        }
        add(i);
        isGrowing = true;
      }
    }

    // Limits can be completely above or below an integral sign.
    for (final tall in [for (final i in found) _ink[i].bounds]) {
      if (tall.height < size * 1.7 || tall.width > tall.height * 0.8) continue;
      final near = Rect.fromLTRB(
        tall.left - size * 0.4,
        tall.top - size * 0.6,
        tall.right + size * 0.8,
        tall.bottom + size * 0.6,
      );
      for (int i = 0; i < _ink.length; i++) {
        final bounds = _ink[i].bounds;
        if (!found.contains(i) &&
            !sign.contains(_ink[i].stroke) &&
            isOnSide(bounds) &&
            bounds.height < size * 1.2 &&
            bounds.width < size * 1.2 &&
            near.contains(bounds.center) &&
            near.overlaps(bounds)) {
          found.add(i);
        }
      }
    }
    return [for (final i in found.toList()..sort()) _ink[i].stroke];
  }

  /// The closest equals sign to the left of [sign] on the same line.
  EqualsSign? signBefore(EqualsSign sign) {
    final size = _writingSize(sign);
    EqualsSign? closest;
    for (final other in equalsSigns) {
      if (other.bounds.right > sign.bounds.left ||
          (other.bounds.center.dy - sign.bounds.center.dy).abs() > size) {
        continue;
      }
      if (closest == null || other.bounds.right > closest.bounds.right) {
        closest = other;
      }
    }
    return closest;
  }

  /// Whether something was written on the line of [sign], starting between it
  /// and [right].
  bool hasInkAfter(EqualsSign sign, double right) => after(
    sign,
  ).any((stroke) => stroke.lowQualityPath.getBounds().left < right);
}

class const _Ink(final Stroke stroke, final Rect bounds);

class EqualsSign {
  new _(this._index, _Ink first, _Ink second)
    : top = first.stroke,
      bottom = second.stroke,
      bounds = first.bounds.expandToInclude(second.bounds);

  final int _index;

  /// The two lines, in the order they were drawn.
  final Stroke top, bottom;
  final Rect bounds;

  bool contains(Stroke stroke) => stroke == top || stroke == bottom;
}
