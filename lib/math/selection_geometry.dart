// This file needs direct access to a stroke's points to copy and scale them.
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/tools/select.dart';

/// The points of [stroke] in page coordinates, in the order they were drawn.
List<Offset> inkPointsOf(Stroke stroke) {
  if (stroke.isShape) {
    final polygon = stroke.highQualityPolygon;
    return [...polygon, if (polygon.isNotEmpty) polygon.first];
  }
  return [for (final point in stroke.points) Offset(point.dx, point.dy)];
}

/// The smallest rectangle containing all of the ink, or null if there's none.
Rect? inkBoundsOf(List<Stroke> strokes) {
  Rect? bounds;
  for (final stroke in strokes) {
    if (stroke.isEmpty) continue;
    final strokeBounds = stroke.highQualityPath.getBounds().inflate(
      stroke.isShape ? stroke.options.size / 2 : 0,
    );
    bounds = bounds?.expandToInclude(strokeBounds) ?? strokeBounds;
  }
  // Avoid dividing by zero for perfectly straight lines
  return bounds?.inflate(1);
}

extension StrokeShape on Stroke {
  /// Whether this is a circle or rectangle, which are drawn as outlines.
  bool get isShape => this is CircleStroke || this is RectangleStroke;
}

/// An exact copy of everything about a stroke that resizing changes.
class _StrokeGeometry {
  new(Stroke stroke)
    : points = List.of(stroke.points),
      size = stroke.options.size,
      simulatePressure = stroke.options.simulatePressure,
      center = stroke is CircleStroke ? stroke.center : null,
      radius = stroke is CircleStroke ? stroke.radius : null,
      rect = stroke is RectangleStroke ? stroke.rect : null;

  final List<PointVector> points;
  final double size;
  final bool simulatePressure;
  final Offset? center;
  final double? radius;
  final Rect? rect;

  /// Applies this geometry to [stroke], scaled by [scale] around [origin].
  void applyTo(Stroke stroke, {double scale = 1, Offset origin = Offset.zero}) {
    Offset transform(Offset p) => scale == 1 ? p : origin + (p - origin) * scale;

    stroke.points.clear();
    if (scale == 1) {
      stroke.points.addAll(points);
    } else {
      for (final point in points) {
        final moved = transform(Offset(point.dx, point.dy));
        stroke.points.add(PointVector(moved.dx, moved.dy, point.pressure));
      }
    }
    stroke.options.size = size * scale;
    stroke.options.simulatePressure = simulatePressure;

    if (stroke is CircleStroke) {
      stroke.center = transform(center!);
      stroke.radius = radius! * scale;
    } else if (stroke is RectangleStroke) {
      stroke.rect = Rect.fromPoints(
        transform(rect!.topLeft),
        transform(rect!.bottomRight),
      );
    }
    stroke.markPolygonNeedsUpdating();
  }
}

/// A snapshot of a selection's size and position, used to resize it
/// and to put it back exactly as it was when undoing.
class SelectionGeometry {
  new capture(List<Stroke> strokes, List<EditorImage> images)
    : _strokes = {
        for (final stroke in strokes) stroke: _StrokeGeometry(stroke),
      },
      _images = {for (final image in images) image: image.dstRect};

  final Map<Stroke, _StrokeGeometry> _strokes;
  final Map<EditorImage, Rect> _images;

  void restore() => applyScaled(1, Offset.zero);

  void applyScaled(double scale, Offset origin) {
    _strokes.forEach((stroke, geometry) {
      geometry.applyTo(stroke, scale: scale, origin: origin);
    });
    _images.forEach((image, rect) {
      image.dstRect = scale == 1
          ? rect
          : Rect.fromPoints(
              origin + (rect.topLeft - origin) * scale,
              origin + (rect.bottomRight - origin) * scale,
            );
    });
  }
}

/// An in-progress drag of the selection's resize handle.
class SelectionResize {
  new _(this._selection, this._before, this._pathBefore, this._center, this._startDistance);

  static const handleRadius = 14.0;
  static const _touchRadius = 36.0;
  static const _minScale = 0.1;
  static const _maxScale = 10.0;

  final SelectResult _selection;
  final SelectionGeometry _before;
  final Path _pathBefore;
  final Offset _center;
  final double _startDistance;
  var _scale = 1.0;

  /// The handle sits at the bottom right of the selection,
  /// but always stays on the page so that it can be reached.
  static Offset handlePosition(Path path, Size pageSize) {
    final corner = path.getBounds().bottomRight;
    return Offset(
      corner.dx.clamp(handleRadius, max(handleRadius, pageSize.width - handleRadius)),
      corner.dy.clamp(handleRadius, max(handleRadius, pageSize.height - handleRadius)),
    );
  }

  /// Returns null if [position] isn't on the resize handle.
  static SelectionResize? tryStart(
    SelectResult selection,
    Offset position,
    Size pageSize,
  ) {
    if (selection.isEmpty) return null;
    final handle = handlePosition(selection.path, pageSize);
    if ((position - handle).distance > _touchRadius) return null;

    final center = selection.path.getBounds().center;
    final distance = (position - center).distance;
    if (distance < 1) return null;

    return SelectionResize._(
      selection,
      SelectionGeometry.capture(selection.strokes, selection.images),
      selection.path,
      center,
      distance,
    );
  }

  void update(Offset position) {
    _scale = ((position - _center).distance / _startDistance).clamp(
      _minScale,
      _maxScale,
    );
    _before.applyScaled(_scale, _center);

    final matrix = Float64List(16)
      ..[0] = _scale
      ..[5] = _scale
      ..[10] = 1
      ..[12] = _center.dx * (1 - _scale)
      ..[13] = _center.dy * (1 - _scale)
      ..[15] = 1;
    _selection.path = _pathBefore.transform(matrix);
  }

  /// Returns the geometry before and after the resize,
  /// or null if nothing changed.
  ({SelectionGeometry before, SelectionGeometry after})? finish() {
    if (_scale == 1) return null;
    return (
      before: _before,
      after: SelectionGeometry.capture(_selection.strokes, _selection.images),
    );
  }
}
