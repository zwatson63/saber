import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/math/calculate_dialog.dart';
import 'package:saber/math/calculator.dart';
import 'package:saber/math/ink_lines.dart';
import 'package:saber/math/live_calculator.dart';
import 'package:saber/math/sum_reader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  late EditorPage page;

  /// Which character each stroke stands for, instead of the real model.
  late Map<Stroke, String> meaning;
  late int timesRead;
  late LiveCalculator calculator;

  Stroke stroke(List<Offset> points, String text) {
    final stroke = Stroke(
      color: Colors.black,
      pressureEnabled: false,
      options: StrokeOptions(size: 2, isComplete: true),
      pageIndex: 0,
      page: page,
      toolId: .fountainPen,
    )..addPoints(points);
    page.insertStroke(stroke);
    meaning[stroke] = text;
    return stroke;
  }

  /// Writes a character that's 20 wide and 30 tall.
  Stroke write(String text, double x, double y) => stroke([
    Offset(x, y),
    Offset(x + 18, y + 8),
    Offset(x + 2, y + 20),
    Offset(x + 18, y + 30),
  ], text);

  List<Stroke> equals(double x, double y) => [
    stroke([
      for (int i = 0; i <= 20; i += 5) Offset(x + i, y + 10),
    ], '='),
    stroke([for (int i = 0; i <= 20; i += 5) Offset(x + i, y + 20)], ''),
  ];

  List<Stroke> line(String text, double x, double y) => [
    for (int i = 0; i < text.length; i++)
      if (text[i] == '=')
        ...equals(x + i * 30, y)
      else
        write(text[i], x + i * 30, y),
  ];

  setUp(() {
    page = EditorPage();
    meaning = {};
    timesRead = 0;
    stows.mathAutoSolve.value = true;
    stows.mathUseDegrees.value = true;
    calculator = LiveCalculator(
      recognizeInk: (strokes) async {
        timesRead++;
        return InkReading(strokes.map((stroke) => meaning[stroke]).join());
      },
    );
    addTearDown(calculator.dispose);
  });

  Future<void> added(List<Stroke> strokes) async {
    for (final stroke in strokes) {
      calculator.onInkChanged(page, added: stroke);
    }
    await calculator.update(page);
  }

  List<String?> answers() => [
    for (final answer in MathAnswers.of(page).value)
      answer.calculation?.value.toPlainText(),
  ];

  test('Finds an equals sign and only its own line', () {
    line('9+9', 100, 100);
    final expression = line('2+3', 100, 160);
    final sign = equals(190, 160);
    line('7+7', 100, 220);
    final lines = InkLines(page.strokes);
    expect(lines.equalsSigns, hasLength(1));
    expect(lines.equalsSigns.single.contains(sign.first), isTrue);
    expect(lines.before(lines.equalsSigns.single), expression);
    expect(lines.after(lines.equalsSigns.single), isEmpty);
  });

  test('Finds both parts of a fraction', () {
    final expression = [
      write('1', 110, 60),
      stroke([
        for (int i = 0; i <= 40; i += 5) Offset(100.0 + i, 100),
      ], '/'),
      write('2', 110, 110),
    ];
    equals(160, 85);
    final lines = InkLines(page.strokes);
    expect(lines.before(lines.equalsSigns.last), expression);
  });

  test('Long sums are worked out once = is written', () async {
    await added(line('1+2+3+4+5+6+7+8+9', 50, 100));
    expect(timesRead, 0, reason: "The model shouldn't run without an =");
    expect(answers(), isEmpty);
    await added(equals(50 + 17 * 30, 100));
    expect(answers(), ['45']);
    expect(timesRead, 1);
  });

  test('Answers follow changes to the sum', () async {
    final strokes = line('2+3=', 100, 100);
    await added(strokes);
    expect(answers(), ['5']);

    page.strokes.remove(strokes[2]);
    calculator.onInkChanged(page);
    expect(answers(), isEmpty, reason: 'Hidden straight away');
    await added([write('4', 160, 100)]);
    expect(answers(), ['6']);

    // Writing your own answer hides it
    await added([write('6', 220, 100)]);
    expect(answers(), isEmpty);
  });

  test('Values are remembered and update answers', () async {
    await added(line('m=5', 100, 100));
    expect(answers(), isEmpty);
    await added(line('m*3=', 100, 200));
    expect(answers(), ['15']);

    final five = page.strokes.firstWhere((s) => meaning[s] == '5');
    page.strokes.remove(five);
    await added([write('7', 160, 100)]);
    expect(answers(), ['21']);
  });

  test('Ordinary algebra is left alone', () async {
    await added(line('y=', 100, 100));
    await added(line('2q+1=', 100, 200));
    expect(answers(), isEmpty);
  });

  test('An answer is hidden after adding it to the page', () async {
    final strokes = line('2+3=', 100, 100);
    await added(strokes);
    calculator.hideAnswer(page, strokes.sublist(0, 3));
    expect(answers(), isEmpty);
    await added([write('1', 100, 400)]);
    expect(answers(), isEmpty);
  });

  test('Nothing happens when switched off', () async {
    await added(line('2+3=', 100, 100));
    stows.mathAutoSolve.value = false;
    calculator.onInkChanged(page);
    expect(answers(), isEmpty);
  });

  testWidgets('The dialog shows the reading and recalculates when fixed', (
    tester,
  ) async {
    AnswerImage? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showCalculateDialog(
              context,
              readInk: () async => const InkReading(r'\frac{1}{4}+m='),
              readValues: () async => {'m': CalcNumber.parse('2')},
              color: Colors.black,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Fraction'), findsOneWidget);

    await tester.enterText(find.byType(TextField), r'5\div0');
    await tester.pumpAndSettle();
    expect(find.text("Can't divide by 0"), findsOneWidget);

    await tester.enterText(find.byType(TextField), r'\sin30');
    await tester.pumpAndSettle();
    expect(find.text('Degrees'), findsOneWidget);

    await tester.runAsync(() async {
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Add to page'),
          )
          .onPressed!();
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(result!.png.sublist(1, 4), 'PNG'.codeUnits);
  });
}
