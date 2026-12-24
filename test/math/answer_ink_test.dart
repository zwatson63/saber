import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/math/calculator.dart';
import 'package:saber/math/ink_lines.dart';
import 'package:saber/math/live_calculator.dart';
import 'package:saber/math/sum_reader.dart';
import 'package:saber/pages/editor/editor.dart';

import '../utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  Future<(EditorState, MathAnswer)> setUpAnswer(WidgetTester tester) async {
    setupMockPathProvider();
    setupMockPrinting();
    await tester.runAsync(FileManager.init);
    stows.editorFingerDrawing.value = true;
    stows.mathAutoSolve.value = true;
    await tester.pumpWidget(
      TranslationProvider(
        child: ScreenshotApp(
          device: GoldenScreenshotDevices.androidTablet.device,
          home: Editor(),
        ),
      ),
    );
    await tester.pump();
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);

    final page = editor.coreInfo.pages.first;
    Stroke add(List<Offset> points) {
      final stroke = Stroke(
        color: Colors.black,
        pressureEnabled: false,
        options: StrokeOptions(size: 4, isComplete: true),
        pageIndex: 0,
        page: page,
        toolId: .fountainPen,
      )..addPoints(points);
      page.insertStroke(stroke);
      return stroke;
    }

    final sum = add([for (int i = 0; i < 6; i++) Offset(300, 400 + i * 12)]);
    for (final y in [420.0, 440.0]) {
      add([for (int i = 0; i < 6; i++) Offset(340 + i * 8, y)]);
    }
    final sign = InkLines(page.strokes).equalsSigns.single;
    final answer = MathAnswer(
      sign: sign,
      strokes: [sum],
      reading: const InkReading('45'),
      size: 60,
      calculation: Calculator().calculate('45'),
    );
    MathAnswers.of(page)
      ..value = [answer]
      ..onTap = editor.onAnswerTapForTesting;
    page.redrawStrokes();
    await tester.pump();
    return (editor, answer);
  }

  Offset toScreen(EditorState editor, Offset position) =>
      editor.coreInfo.pages.first.renderBox!.localToGlobal(position);

  testGoldens('Tapping an answer writes it on the page', (tester) async {
    final (editor, answer) = await setUpAnswer(tester);
    final page = editor.coreInfo.pages.first;
    expect(page.strokes, hasLength(3));

    await tester.tapAt(toScreen(editor, answer.box.center));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Write on page'));
    await tester.pump(const Duration(seconds: 1));
    expect(page.strokes, hasLength(3 + answer.ink.length));
    expect(MathAnswers.of(page).value, isEmpty);

    editor.undo();
    expect(page.strokes, hasLength(3));
    await tester.pump(const Duration(seconds: 2));
  });

  testGoldens('Selecting an answer turns it into ink', (tester) async {
    final (editor, answer) = await setUpAnswer(tester);
    final page = editor.coreInfo.pages.first;
    editor.currentTool = Select.currentSelect;
    await tester.pump();

    final box = answer.box.inflate(8);
    final gesture = await tester.startGesture(toScreen(editor, box.topLeft));
    for (final corner in [
      box.topRight,
      box.bottomRight,
      box.bottomLeft,
      box.topLeft,
    ]) {
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(toScreen(editor, corner));
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 50));

    expect(page.strokes, hasLength(3 + answer.ink.length));
    expect(
      Select.currentSelect.selectResult.strokes.toSet(),
      answer.ink.toSet(),
      reason: 'So that it can be moved or copied right away',
    );
    Select.currentSelect.unselect();
    await tester.pump(const Duration(seconds: 2));
  });
}
