// Prepares pen strokes for the InkTeX handwritten maths model.
//
// This is a Dart port of `ml/v2/ink_preprocess.py` and
// `ml/v2/vision_raster.py` from https://github.com/Wosca/inktex
// Copyright (c) 2026 Oscar Laredo, MIT License.
//
// The numbers must match the Python code closely or accuracy quietly drops,
// so test/math/ink_features_test.dart compares both.

import 'dart:math';
import 'dart:typed_data';

const _chunkSize = 8;
const _chunkHop = 7;
const _pointDim = 20;
const _metaDim = 10;
const _chunkBuckets = [128, 256, 512, 768];
const _maxChunks = 768;
const _spacing = 0.05;
const _dedupe = 1e-3;
const _clip = 32.0;

const _height = 192;
const _widthBuckets = [256, 512, 768, 1024, 1536];
const _padding = 12;
const _glyphPx = 40.0;
const _supersample = 3;

typedef InkPoint = Point<double>;

/// The model's inputs for one expression.
class InkFeatures {
  new({
    required this.chunkCount,
    required this.chunkPoints,
    required this.chunkPointMask,
    required this.chunkMeta,
    required this.chunkMask,
    required this.imageBucket,
    required this.imageWidth,
    required this.image,
  });

  /// The number of chunks including padding.
  final int chunkCount;
  final Float32List chunkPoints;

  /// 1 where a point is padding.
  final Uint8List chunkPointMask;
  final Float32List chunkMeta;

  /// 1 where a chunk is padding.
  final Uint8List chunkMask;

  final int imageBucket;
  final int imageWidth;

  /// Two channels (ink, then drawing order) of [_height] x [imageBucket].
  final Float32List image;

  /// Returns null if there is no ink.
  static InkFeatures? from(List<List<InkPoint>> rawStrokes) {
    final strokes = [
      for (final stroke in rawStrokes)
        [
          for (final p in stroke)
            if (p.x.isFinite && p.y.isFinite) p,
        ],
    ]..removeWhere((stroke) => stroke.isEmpty);
    if (strokes.isEmpty) return null;

    final chunks = _Chunks(strokes);
    final raster = _rasterize(strokes);
    return InkFeatures(
      chunkCount: chunks.bucket,
      chunkPoints: chunks.points,
      chunkPointMask: chunks.pointMask,
      chunkMeta: chunks.meta,
      chunkMask: chunks.mask,
      imageBucket: raster.bucket,
      imageWidth: raster.width,
      image: raster.pixels,
    );
  }
}

class _Bounds {
  new(Iterable<InkPoint> points) {
    for (final p in points) {
      left = min(left, p.x);
      right = max(right, p.x);
      top = min(top, p.y);
      bottom = max(bottom, p.y);
    }
  }
  var left = double.infinity, top = double.infinity;
  var right = double.negativeInfinity, bottom = double.negativeInfinity;
  double get width => right - left;
  double get height => bottom - top;
}

double _median(List<double> values) {
  final sorted = List.of(values)..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
}

double _log1p(double x) => x.abs() < 1e-5 ? x - x * x / 2 : log(1 + x);

double _glyphScale(List<List<InkPoint>> strokes) {
  final all = _Bounds(strokes.expand((s) => s));
  final largest = max(max(all.height, all.width), 1e-6);
  final sizes = <double>[];
  for (final stroke in strokes) {
    final b = _Bounds(stroke);
    final size = max(b.height, 0.5 * b.width);
    if (size > 1e-6 * largest) sizes.add(size);
  }
  if (sizes.isEmpty) return largest;
  final low = max(all.height > 1e-6 ? 0.08 * all.height : 1e-6, 1e-6);
  final high = max(max(all.height, largest * 0.5), low);
  return _median(sizes).clamp(low, high);
}

List<InkPoint> _dedupeStroke(List<InkPoint> stroke) {
  if (stroke.length <= 2) return stroke;
  final kept = [stroke.first];
  for (int i = 1; i < stroke.length - 1; i++) {
    if (stroke[i].distanceTo(kept.last) >= _dedupe) kept.add(stroke[i]);
  }
  return kept..add(stroke.last);
}

/// Spaces points evenly along the stroke, keeping both ends.
(List<InkPoint>, double) _resample(List<InkPoint> stroke, double spacing) {
  if (stroke.length <= 1) return (List.of(stroke), 0);
  final lengths = Float64List(stroke.length);
  for (int i = 1; i < stroke.length; i++) {
    lengths[i] = lengths[i - 1] + stroke[i].distanceTo(stroke[i - 1]);
  }
  final total = lengths.last;
  if (total <= 1e-9) return ([stroke.first], 0);

  final steps = (total / spacing).floor();
  final List<double> targets;
  if (steps <= 0) {
    targets = [0, total];
  } else {
    targets = [for (int i = 0; i <= steps; i++) i * spacing];
    if (total - targets.last > 1e-6 * max(1.0, total)) {
      targets.add(total);
    } else {
      targets.last = total;
    }
  }

  final result = <InkPoint>[];
  int segment = 0;
  for (final target in targets) {
    if (target >= total) {
      result.add(stroke.last);
      continue;
    }
    while (segment < stroke.length - 2 && lengths[segment + 1] <= target) {
      segment++;
    }
    final a = stroke[segment], b = stroke[segment + 1];
    final span = lengths[segment + 1] - lengths[segment];
    final t = span <= 0 ? 0.0 : (target - lengths[segment]) / span;
    result.add(Point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
  }
  return (result, total);
}

int _countChunks(int points) => points <= _chunkSize
    ? 1
    : 1 + ((points - _chunkSize) / _chunkHop).ceil();

class _Chunks {
  new(List<List<InkPoint>> strokes) {
    final h = _glyphScale(strokes);
    final all = _Bounds(strokes.expand((s) => s));
    final originX = 0.5 * (all.left + all.right);
    final originY = _median([
      for (final stroke in strokes)
        () {
          final b = _Bounds(stroke);
          return 0.5 * (b.top + b.bottom);
        }(),
    ]);
    final normalized = [
      for (final stroke in strokes)
        _dedupeStroke([
          for (final p in stroke) Point((p.x - originX) / h, (p.y - originY) / h),
        ]),
    ];

    var spacing = _spacing;
    late List<(List<InkPoint>, double)> resampled;
    for (final factor in const [1.0, 1.35, 1.8, 2.5, 3.5, 5.0, 7.5]) {
      spacing = _spacing * factor;
      resampled = [for (final s in normalized) _resample(s, spacing)];
      final count = resampled.fold(0, (n, s) => n + _countChunks(s.$1.length));
      if (count <= _maxChunks) break;
    }

    final totalPoints = resampled.fold(0, (n, s) => n + s.$1.length);
    final chunkPoints = <Float64List>[];
    final chunkLengths = <int>[];
    final chunkMeta = <List<double>>[];
    int cursor = 0;
    InkPoint? previousEnd;

    for (int s = 0; s < resampled.length; s++) {
      final (stroke, arc) = resampled[s];
      final n = stroke.length;
      final b = _Bounds(stroke);
      final midX = 0.5 * (b.left + b.right), midY = 0.5 * (b.top + b.bottom);
      final extent = max(b.width, b.height);
      final scale = max(extent, 1e-4);
      final strokeIndex = _log1p(s.toDouble()) / 5;
      final features = Float64List(n * _pointDim);

      final sines = Float64List(n), cosines = Float64List(n)..fillRange(0, n, 1);
      var lastSin = 0.0, lastCos = 1.0;
      for (int i = 1; i < n; i++) {
        final dx = stroke[i].x - stroke[i - 1].x;
        final dy = stroke[i].y - stroke[i - 1].y;
        final step = sqrt(dx * dx + dy * dy);
        if (step > 1e-9) {
          lastSin = dy / step;
          lastCos = dx / step;
        }
        sines[i] = lastSin;
        cosines[i] = lastCos;
      }
      if (n > 1) {
        sines[0] = sines[1];
        cosines[0] = cosines[1];
      }

      for (int i = 0; i < n; i++) {
        final p = stroke[i];
        final dx = i == 0 ? 0.0 : p.x - stroke[i - 1].x;
        final dy = i == 0 ? 0.0 : p.y - stroke[i - 1].y;
        final f = i * _pointDim;
        features[f] = p.x.clamp(-_clip, _clip);
        features[f + 1] = p.y.clamp(-_clip, _clip);
        features[f + 2] = (p.x - midX) / scale;
        features[f + 3] = (p.y - midY) / scale;
        features[f + 4] = dx.clamp(-_clip, _clip);
        features[f + 5] = dy.clamp(-_clip, _clip);
        features[f + 6] = sines[i];
        features[f + 7] = cosines[i];
        features[f + 8] = i < 2
            ? 0
            : sines[i] * cosines[i - 1] - cosines[i] * sines[i - 1];
        features[f + 9] = i < 2
            ? 1
            : cosines[i] * cosines[i - 1] + sines[i] * sines[i - 1];
        features[f + 10] = _log1p(sqrt(dx * dx + dy * dy) / max(spacing, 1e-4));
        features[f + 11] = n > 1 ? i / (n - 1) : 0;
        features[f + 12] = strokeIndex;
        features[f + 13] = (cursor + i) / max(totalPoints - 1, 1);
        // 14 to 19: start, end, timing (Saber has none) and the pen-up jump.
      }
      features[14] = 1;
      features[(n - 1) * _pointDim + 15] = 1;
      if (previousEnd != null) {
        features[18] = (stroke.first.x - previousEnd.x).clamp(-_clip, _clip);
        features[19] = (stroke.first.y - previousEnd.y).clamp(-_clip, _clip);
      }
      previousEnd = stroke.last;
      cursor += n;

      final isDot = n == 1 || (extent < 0.22 && arc < 0.30);
      final strokeChunks = _countChunks(n);
      for (int c = 0; c < strokeChunks; c++) {
        if (chunkPoints.length >= _maxChunks) break;
        final start = c * _chunkHop;
        final end = min(start + _chunkSize, n);
        final part = stroke.sublist(start, end);
        final pb = _Bounds(part);
        var cx = 0.0, cy = 0.0, partArc = 0.0;
        for (int i = 0; i < part.length; i++) {
          cx += part[i].x;
          cy += part[i].y;
          if (i > 0) partArc += part[i].distanceTo(part[i - 1]);
        }
        cx /= part.length;
        cy /= part.length;
        chunkPoints.add(
          Float64List.sublistView(features, start * _pointDim, end * _pointDim),
        );
        chunkLengths.add(end - start);
        chunkMeta.add([
          cx.clamp(-_clip, _clip),
          cy.clamp(-_clip, _clip),
          _log1p(pb.width),
          _log1p(pb.height),
          _log1p(partArc),
          features[start * _pointDim + 11],
          features[(end - 1) * _pointDim + 11],
          strokeIndex,
          _log1p(c.toDouble()) / 4,
          isDot ? 1 : 0,
        ]);
      }
    }

    final valid = chunkPoints.length;
    bucket = _chunkBuckets.firstWhere(
      (b) => valid <= b,
      orElse: () => _chunkBuckets.last,
    );
    points = Float32List(bucket * _chunkSize * _pointDim);
    pointMask = Uint8List(bucket * _chunkSize)
      ..fillRange(0, bucket * _chunkSize, 1);
    meta = Float32List(bucket * _metaDim);
    mask = Uint8List(bucket)..fillRange(0, bucket, 1);
    for (int c = 0; c < valid; c++) {
      points.setAll(c * _chunkSize * _pointDim, chunkPoints[c]);
      pointMask.fillRange(c * _chunkSize, c * _chunkSize + chunkLengths[c], 0);
      meta.setAll(c * _metaDim, chunkMeta[c]);
      mask[c] = 0;
    }
  }

  late final int bucket;
  late final Float32List points;
  late final Uint8List pointMask;
  late final Float32List meta;
  late final Uint8List mask;
}

({int bucket, int width, Float32List pixels}) _rasterize(
  List<List<InkPoint>> strokes,
) {
  final bounds = _Bounds(strokes.expand((s) => s));
  const innerHeight = _height - 2.0 * _padding;
  final innerWidth = _widthBuckets.last - 2.0 * _padding;

  var scale = _glyphPx / max(_glyphScale(strokes), 1e-6);
  if (bounds.height > 1e-9) scale = min(scale, innerHeight / bounds.height);
  if (bounds.width > 1e-9) scale = min(scale, innerWidth / bounds.width);

  final usedWidth = (bounds.width * scale + 2 * _padding).ceil();
  final bucket = _widthBuckets.firstWhere(
    (b) => usedWidth <= b,
    orElse: () => _widthBuckets.last,
  );
  final offsetX = _padding - bounds.left * scale;
  final offsetY = (_height - bounds.height * scale) / 2 - bounds.top * scale;

  const ss = _supersample;
  final w = bucket * ss;
  const h = _height * ss;
  final ink = Uint8List(w * h);
  final order = Uint8List(w * h);
  final lineWidth = max(1, (max(1.6, min(3.6, _glyphPx / 14)) * ss).round());
  final radius = lineWidth / 2;

  /// Fills every pixel within [radius] of the line from a to b.
  void drawSegment(double ax, double ay, double bx, double by, int value) {
    final dx = bx - ax, dy = by - ay;
    final lengthSquared = dx * dx + dy * dy;
    final x0 = max(0, (min(ax, bx) - radius).floor());
    final x1 = min(w - 1, (max(ax, bx) + radius).ceil());
    final y0 = max(0, (min(ay, by) - radius).floor());
    final y1 = min(h - 1, (max(ay, by) + radius).ceil());
    for (int y = y0; y <= y1; y++) {
      for (int x = x0; x <= x1; x++) {
        final t = lengthSquared == 0
            ? 0.0
            : (((x - ax) * dx + (y - ay) * dy) / lengthSquared).clamp(0.0, 1.0);
        final ex = ax + t * dx - x, ey = ay + t * dy - y;
        if (ex * ex + ey * ey <= radius * radius) {
          ink[y * w + x] = 1;
          order[y * w + x] = value;
        }
      }
    }
  }

  final totalPoints = strokes.fold(0, (n, s) => n + s.length);
  int start = 0;
  for (final stroke in strokes) {
    double? previousX, previousY;
    for (int i = 0; i < stroke.length; i++) {
      final x = (stroke[i].x * scale + offsetX) * ss;
      final y = (stroke[i].y * scale + offsetY) * ss;
      final isEnd = i == 0 || i == stroke.length - 1;
      if (!isEnd && max((x - previousX!).abs(), (y - previousY!).abs()) < 1) {
        continue;
      }
      final value = 1 + (254 * (start + i) / max(totalPoints - 1, 1)).round();
      drawSegment(previousX ?? x, previousY ?? y, x, y, value);
      previousX = x;
      previousY = y;
    }
    start += stroke.length;
  }

  // Shrink to the final size: average the ink, take the latest drawing order.
  final pixels = Float32List(2 * _height * bucket);
  const orderOffset = _height;
  for (int y = 0; y < _height; y++) {
    for (int x = 0; x < bucket; x++) {
      int covered = 0, latest = 0;
      for (int sy = y * ss; sy < (y + 1) * ss; sy++) {
        for (int sx = x * ss; sx < (x + 1) * ss; sx++) {
          covered += ink[sy * w + sx];
          latest = max(latest, order[sy * w + sx]);
        }
      }
      if (covered == 0) continue;
      pixels[y * bucket + x] = (255 * covered / (ss * ss)).round() / 255;
      pixels[(orderOffset + y) * bucket + x] = latest / 255;
    }
  }

  return (bucket: bucket, width: min(bucket, max(16, usedWidth)), pixels: pixels);
}
