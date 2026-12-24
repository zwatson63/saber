import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saber/math/calculator.dart';
import 'package:saber/math/math_recognizer.dart';

import 'math_fixture.dart';
import 'sum_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Reads handwritten maths on the device', (tester) async {
    await tester.runAsync(() async {
      await MathRecognizer.download();
      expect(await MathRecognizer.isDownloaded(), isTrue);

      for (final example in jsonDecode(mathFixture) as List) {
        final stopwatch = Stopwatch()..start();
        final latex = await MathRecognizer.recognize([
          for (final stroke in example['strokes'] as List)
            [
              for (final p in stroke as List)
                Point((p[0] as num).toDouble(), (p[1] as num).toDouble()),
            ],
        ]);
        debugPrint('MATH ${stopwatch.elapsedMilliseconds} ms: $latex');
        expect(latex, example['latex']);
      }

      for (final example in jsonDecode(sumFixture) as List) {
        final stopwatch = Stopwatch()..start();
        final reading = await MathRecognizer.recognizeSum([
          for (final stroke in example['strokes'] as List)
            [
              for (final p in stroke as List)
                Point((p[0] as num).toDouble(), (p[1] as num).toDouble()),
            ],
        ]);
        final answer = Calculator().calculate(reading.latex).value;
        debugPrint(
          'SUM ${stopwatch.elapsedMilliseconds} ms: ${reading.latex} '
          '= ${answer.toPlainText()}${reading.isUnsure ? ' (unsure)' : ''}',
        );
        expect(
          answer.toPlainText(),
          Calculator().calculate(example['latex']).value.toPlainText(),
        );
      }
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
