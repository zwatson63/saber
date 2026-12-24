// This file needs direct access to a stroke's points to cut it into pieces.
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/eraser.dart';

/// An eraser that only removes the parts of strokes that it touches.
class PartialEraser extends Eraser {
  new({super.size});

  static const sizes = {'S': 3.0, 'M': 6.0, 'L': 14.0};

  /// The kind of eraser that the user has chosen.
  static Eraser get preferred => stows.eraserErasesPart.value
      ? PartialEraser(size: stows.partialEraserSize.value)
      : Eraser();

  /// Whether choosing [other] would change anything.
  static bool isSameEraser(Eraser a, Eraser b) =>
      a.runtimeType == b.runtimeType && a.size == b.size;

  /// Strokes that existed before this drag, and have been cut.
  final _removed = <Stroke>[];

  /// The pieces that are left of them.
  final _pieces = <Stroke>{};

  Offset? _previous;

  /// Erases between the last position in this drag and [position].
  /// Returns whether [strokes] changed.
  bool eraseTo(Offset position, List<Stroke> strokes) {
    final from = _previous ?? position;
    _previous = position;

    bool hasChanged = false;
    for (int i = strokes.length - 1; i >= 0; i--) {
      final stroke = strokes[i];
      final pieces = cut(stroke, from, position, size);
      if (pieces == null) continue;
      hasChanged = true;
      if (!_pieces.remove(stroke)) _removed.add(stroke);
      _pieces.addAll(pieces);
      // Keep the pieces where the stroke was, so that nothing is reordered.
      strokes.replaceRange(i, i + 1, pieces);
    }
    return hasChanged;
  }

  /// Ends the drag, and returns what changed.
  ({List<Stroke> removed, List<Stroke> pieces}) finish() {
    final result = (removed: List.of(_removed), pieces: _pieces.toList());
    _removed.clear();
    _pieces.clear();
    _previous = null;
    return result;
  }

  static double _distanceToLine(Offset p, Offset a, Offset b) {
    final line = b - a;
    if (line.distanceSquared == 0) return (p - a).distance;
    final t = ((p - a).dx * line.dx + (p - a).dy * line.dy) /
        line.distanceSquared;
    return (p - (a + line * t.clamp(0.0, 1.0))).distance;
  }

  /// Returns what's left of [stroke] after erasing within [radius]
  /// of the line [from]-[to], or null if the eraser didn't touch it.
  @visibleForTesting
  static List<Stroke>? cut(
    Stroke stroke,
    Offset from,
    Offset to,
    double radius,
  ) {
    // Touching the edge of a thick line should also erase it
    final reach = radius + stroke.options.size * 0.3;
    final isShape = stroke is CircleStroke || stroke is RectangleStroke;
    final bounds = stroke.lowQualityPath.getBounds().inflate(
      reach + (isShape ? stroke.options.size : 0),
    );
    if (!bounds.overlaps(Rect.fromPoints(from, to).inflate(0.01))) return null;

    // Work out a fountain pen's changing width before cutting it,
    // or the pieces would look different.
    if (!isShape) stroke.highQualityPolygon;
    final points = _outlineOf(stroke);
    if (points.isEmpty) return null;

    bool isErased(Offset p) => _distanceToLine(p, from, to) <= reach;

    final pieces = <List<PointVector>>[];
    var piece = <PointVector>[];
    bool hasErased = false;
    PointVector? previous;
    bool wasErased = false;

    void visit(PointVector point, {required bool isOriginal}) {
      final erased = isErased(Offset(point.dx, point.dy));
      if (erased) {
        hasErased = true;
        if (!wasErased && previous != null) {
          // The last place before the gap
          if (piece.isEmpty || piece.last != previous) piece.add(previous!);
          pieces.add(piece);
          piece = [];
        }
      } else if (isOriginal || wasErased) {
        piece.add(point);
      }
      wasErased = erased;
      previous = point;
    }

    visit(points.first, isOriginal: true);
    for (int i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final start = Offset(a.dx, a.dy), end = Offset(b.dx, b.dy);
      // Long lines have few points, so look between them too
      final steps = max(1, (end - start).distance.ceil());
      for (int step = 1; step < steps; step++) {
        final t = step / steps;
        final p = Offset.lerp(start, end, t)!;
        final pressure = a.pressure == null || b.pressure == null
            ? null
            : a.pressure! + (b.pressure! - a.pressure!) * t;
        visit(PointVector(p.dx, p.dy, pressure), isOriginal: false);
      }
      visit(b, isOriginal: true);
    }
    if (piece.isNotEmpty) pieces.add(piece);
    if (!hasErased) return null;

    final length = _lengthOf(points);
    return [
      for (final piece in pieces)
        // Don't leave specks behind
        if (_lengthOf(piece) >= 1)
          _pieceOf(
            stroke,
            piece,
            fullLength: length,
            isStart: !isShape && piece.first == points.first,
            isEnd: !isShape && piece.last == points.last,
          ),
    ];
  }

  static double _lengthOf(List<PointVector> points) {
    double length = 0;
    for (int i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      length += Offset(b.dx - a.dx, b.dy - a.dy).distance;
    }
    return length;
  }

  static List<PointVector> _outlineOf(Stroke stroke) {
    if (stroke is CircleStroke) {
      return [
        for (int i = 0; i <= 96; i++)
          PointVector(
            stroke.center.dx + stroke.radius * cos(i / 48 * pi),
            stroke.center.dy + stroke.radius * sin(i / 48 * pi),
          ),
      ];
    } else if (stroke is RectangleStroke) {
      final Rect(:topLeft, :topRight, :bottomLeft, :bottomRight) = stroke.rect;
      return [
        for (final p in [topLeft, topRight, bottomRight, bottomLeft, topLeft])
          PointVector(p.dx, p.dy),
      ];
    }
    return stroke.points;
  }

  static Stroke _pieceOf(
    Stroke stroke,
    List<PointVector> points, {
    required double fullLength,
    required bool isStart,
    required bool isEnd,
  }) {
    final options = stroke.options;
    final isShape = stroke is CircleStroke || stroke is RectangleStroke;

    /// Only the original ends stay pointed. 0 turns the taper off.
    double taper(StrokeEndOptions end, bool isOriginal) =>
        isOriginal && end.taperEnabled ? end.customTaper ?? fullLength : 0;

    return Stroke(
      color: stroke.color,
      pressureEnabled: !isShape && stroke.pressureEnabled,
      options: options.copyWith(
        start: options.start.copyWith(
          customTaper: taper(options.start, isStart),
        ),
        end: options.end.copyWith(customTaper: taper(options.end, isEnd)),
        simulatePressure: false,
        smoothing: isShape ? 0 : null,
        streamline: isShape ? 0 : null,
        isComplete: true,
      ),
      pageIndex: stroke.pageIndex,
      page: stroke.page,
      toolId: stroke.toolId,
    )..points.addAll(points);
  }
}
