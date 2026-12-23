import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/math/ink_features.dart';
import 'package:saber/math/math_recognizer.dart';

void main() {
  final examples =
      jsonDecode(File('test/math/ink_fixture.json').readAsStringSync()) as List;

  for (final example in examples) {
    test('InkFeatures match the Python code for ${example['latex']}', () {
      final features = InkFeatures.from([
        for (final stroke in example['strokes'] as List)
          [
            for (final p in stroke as List)
              Point((p[0] as num).toDouble(), (p[1] as num).toDouble()),
          ],
      ])!;
      final valid = example['valid'] as int;

      expect(features.chunkCount, example['bucket']);
      expect(features.chunkMask.where((m) => m == 0), hasLength(valid));
      expect(
        features.chunkPointMask.take(valid * 8).join(),
        example['pointMask'],
      );
      void expectClose(List<double> actual, List expected, String name) {
        double worst = 0;
        for (int i = 0; i < expected.length; i++) {
          worst = max(worst, (actual[i] - (expected[i] as num)).abs());
        }
        expect(worst, lessThan(1e-4), reason: name);
      }

      expectClose(features.chunkPoints, example['points'] as List, 'points');
      expectClose(features.chunkMeta, example['meta'] as List, 'meta');

      expect(features.imageBucket, example['imageBucket']);
      expect(features.imageWidth, example['imageWidth']);
      final image = zlib.decode(base64Decode(example['image'] as String));
      expect(features.image, hasLength(image.length));
      double difference = 0;
      for (int i = 0; i < image.length; i++) {
        difference += (features.image[i] * 255 - image[i]).abs();
      }
      // Line edges are drawn slightly differently, which the model tolerates.
      expect(difference / image.length, lessThan(1.5));
    });
  }

  test('InkFeatures handles no ink and a single dot', () {
    expect(InkFeatures.from([]), isNull);
    expect(InkFeatures.from([[]]), isNull);
    final dot = InkFeatures.from([
      [const Point(5, 5)],
    ])!;
    expect(dot.chunkPoints.every((v) => v.isFinite), isTrue);
    expect(dot.image.every((v) => v.isFinite), isTrue);
  });

  test('tokensToLatex keeps commands separate from letters', () {
    expect(
      MathRecognizer.tokensToLatex([r'\omega', 't', '=', r'\pi', '2']),
      r'\omega t=\pi2',
    );
  });
}
