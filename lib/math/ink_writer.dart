import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';

/// Writes numbers with pen strokes, so that answers are ordinary ink:
/// they can be selected, moved, erased, and used in the next sum.
abstract final class InkWriter {
  static const _gap = 0.2;

  static List<Offset> _arc(
    double x,
    double y,
    double radiusX,
    double radiusY,
    double from,
    double to,
  ) {
    final steps = max(8, ((to - from).abs() / 14).ceil());
    return [
      for (int i = 0; i <= steps; i++)
        () {
          final angle = (from + (to - from) * i / steps) * pi / 180;
          return Offset(x + radiusX * cos(angle), y + radiusY * sin(angle));
        }(),
    ];
  }

  /// Each character's lines. They're 1 tall, with y going down.
  static final Map<String, List<List<Offset>>> _characters = {
    '0': [_arc(.29, .5, .27, .5, -80, -440)],
    '1': const [
      [Offset(.06, .2), Offset(.2, 0), Offset(.2, 1)],
    ],
    '2': [
      [
        ..._arc(.27, .27, .25, .27, -170, 30),
        const Offset(.03, 1),
        const Offset(.56, 1),
      ],
    ],
    '3': [
      [
        ..._arc(.25, .25, .24, .25, -150, 80),
        ..._arc(.25, .74, .28, .26, -80, 150),
      ],
    ],
    '4': const [
      [Offset(.4, 0), Offset(.02, .66), Offset(.58, .66)],
      [Offset(.44, .36), Offset(.42, 1)],
    ],
    '5': [
      [
        const Offset(.52, 0),
        const Offset(.1, 0),
        const Offset(.06, .44),
        ..._arc(.27, .68, .27, .32, -140, 140),
      ],
    ],
    '6': [
      [
        const Offset(.46, 0),
        const Offset(.2, .25),
        ..._arc(.29, .7, .25, .3, -165, -535),
      ],
    ],
    '7': const [
      [Offset(.02, 0), Offset(.55, 0), Offset(.2, 1)],
    ],
    '8': [
      [
        ..._arc(.28, .25, .2, .25, -30, -270),
        ..._arc(.28, .75, .26, .25, -90, 270),
        ..._arc(.28, .25, .2, .25, 90, -30),
      ],
    ],
    '9': [
      [
        ..._arc(.27, .29, .25, .29, -20, -380),
        const Offset(.5, .4),
        const Offset(.42, 1),
      ],
    ],
    '.': const [
      [Offset(.06, .96), Offset(.08, 1), Offset(.05, 1)],
    ],
    '-': const [
      [Offset(.04, .52), Offset(.46, .52)],
    ],
    '×': const [
      [Offset(.06, .32), Offset(.46, .78)],
      [Offset(.46, .32), Offset(.06, .78)],
    ],
    '=': const [
      [Offset(.04, .38), Offset(.5, .38)],
      [Offset(.04, .64), Offset(.5, .64)],
    ],
  };

  /// Lines for [text], and how wide it is. The height of a digit is 1.
  static (List<List<Offset>>, double) _layOut(String text) {
    final lines = <List<Offset>>[];
    double x = 0;
    for (final character in text.split('')) {
      final shape = _characters[character];
      if (shape == null) continue;
      double width = 0;
      for (final line in shape) {
        lines.add([for (final p in line) p.translate(x, 0)]);
        for (final p in line) width = max(width, p.dx);
      }
      x += width + _gap;
    }
    return (lines, max(0, x - _gap));
  }

  static List<List<Offset>> _transform(
    List<List<Offset>> lines,
    double scale,
    Offset offset,
  ) => [
    for (final line in lines) [for (final p in line) p * scale + offset],
  ];

  /// Lines for an answer like `-1.5`, `3e23` or `1/3`.
  /// [prefix] is written in front of it.
  @visibleForTesting
  static (List<List<Offset>>, double) layOutAnswer(
    String answer, {
    String prefix = '',
  }) {
    if (answer.contains('/')) {
      final isNegative = answer.startsWith('-');
      final [top, bottom] = answer.replaceFirst('-', '').split('/');
      final (start, startWidth) = _layOut('$prefix${isNegative ? '-' : ''}');
      final (topLines, topWidth) = _layOut(top);
      final (bottomLines, bottomWidth) = _layOut(bottom);
      const scale = 0.8;
      final x = startWidth == 0 ? 0.0 : startWidth + _gap * 1.5;
      final width = max(topWidth, bottomWidth) * scale + 0.2;
      return (
        [
          ...start,
          ..._transform(
            topLines,
            scale,
            Offset(x + (width - topWidth * scale) / 2, 0.36 - scale),
          ),
          [Offset(x, 0.52), Offset(x + width, 0.52)],
          ..._transform(
            bottomLines,
            scale,
            Offset(x + (width - bottomWidth * scale) / 2, 0.68),
          ),
        ],
        x + width,
      );
    }

    final [mantissa, ...exponent] = answer.split('e');
    final (lines, width) = _layOut(
      '$prefix$mantissa${exponent.isEmpty ? '' : '×10'}',
    );
    if (exponent.isEmpty) return (lines, width);
    const scale = 0.55;
    final (power, powerWidth) = _layOut(exponent.first);
    final x = width + _gap * 0.6;
    return (
      [...lines, ..._transform(power, scale, Offset(x, -0.3))],
      x + powerWidth * scale,
    );
  }

  /// Writes [answer] in the same pen as [like].
  /// Its left side is at [start], and the middle of its digits at start.dy.
  static List<Stroke> write(
    String answer, {
    required Offset start,
    required double height,
    required Stroke like,
    String prefix = '',
    double? maxWidth,
  }) {
    var (lines, width) = layOutAnswer(answer, prefix: prefix);
    final size = maxWidth == null || width * height <= maxWidth
        ? height
        : max(height * 0.3, maxWidth / width);
    lines = _transform(lines, size, start.translate(0, -size / 2));
    return [
      for (final line in lines)
        Stroke(
          color: like.color,
          pressureEnabled: false,
          options: like.options.copyWith(
            // Thick pens would fill in the numbers
            size: min(like.options.size, size * 0.14),
            simulatePressure: false,
            streamline: 0,
            start: like.options.start.copyWith(customTaper: 0),
            end: like.options.end.copyWith(customTaper: 0),
            isComplete: true,
          ),
          pageIndex: like.pageIndex,
          page: like.page,
          toolId: like.toolId,
        )..addPoints(_smooth(line, size * 0.08)),
    ];
  }

  /// Adds points along straight lines, like a real pen.
  static List<Offset> _smooth(List<Offset> line, double spacing) => [
    line.first,
    for (int i = 1; i < line.length; i++)
      ...() {
        final a = line[i - 1], b = line[i];
        final steps = max(1, ((b - a).distance / spacing).ceil());
        return [
          for (int step = 1; step <= steps; step++)
            Offset.lerp(a, b, step / steps)!,
        ];
      }(),
  ];
}
