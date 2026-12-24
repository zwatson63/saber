import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/math/calculator.dart';
import 'package:saber/math/ink_lines.dart';
import 'package:saber/math/ink_writer.dart';
import 'package:saber/math/math_recognizer.dart';
import 'package:saber/math/selection_geometry.dart';
import 'package:saber/math/sum_reader.dart';

/// An answer shown beside a handwritten equals sign.
class MathAnswer {
  new({
    required this.sign,
    required this.strokes,
    required this.reading,
    required this.size,
    required this.calculation,
    this.isChained = false,
  });

  final EqualsSign sign;

  /// All of the ink to the left of the equals sign.
  final List<Stroke> strokes;

  final InkReading reading;

  /// How tall the writing is.
  final double size;

  /// Null if it couldn't be worked out.
  final Calculation? calculation;

  /// Whether this carries on from the answer before it, like `× 2 =`.
  final bool isChained;

  bool get isUnsure => reading.isUnsure || (calculation?.isGuess ?? false);

  Offset get _start =>
      sign.bounds.centerRight + Offset(size * 0.35, 0);

  /// The answer as pen strokes, ready to go on the page.
  late final List<Stroke> ink = calculation == null
      ? const []
      : InkWriter.write(
          calculation!.value.toPlainText(),
          start: _start,
          height: size * 0.9,
          like: sign.top,
          maxWidth: max(size, sign.top.page.size.width - _start.dx - 10),
        );

  /// Where the answer is on the page.
  late final Rect box =
      inkBoundsOf(ink) ??
      Rect.fromLTWH(_start.dx, _start.dy - size / 2, size * 0.7, size);

  MathAnswer movedTo(EqualsSign sign, double size) => MathAnswer(
    sign: sign,
    strokes: strokes,
    reading: reading,
    size: size,
    calculation: calculation,
    isChained: isChained,
  );
}

/// The answers on one page.
class MathAnswers extends ValueNotifier<List<MathAnswer>> {
  new _() : super(const []);

  static final _byPage = Expando<MathAnswers>();
  static MathAnswers of(EditorPage page) => _byPage[page] ??= MathAnswers._();

  /// Called with where the screen was tapped.
  void Function(MathAnswer answer, Offset position)? onTap;
}

typedef InkRecognizer = Future<InkReading> Function(List<Stroke> strokes);

/// Works out sums as they're written.
class LiveCalculator {
  new({this.recognizeInk = recognizeStrokes, this.onTap});

  static final log = Logger('LiveCalculator');

  /// How long to wait after the pen lifts.
  static const delay = Duration(milliseconds: 800);

  final InkRecognizer recognizeInk;
  final void Function(EditorPage page, MathAnswer answer, Offset position)?
  onTap;

  Timer? _timer;
  var _isDisposed = false;
  final _changed = <Stroke>{};

  /// What each `m = 5` line was read as, to avoid reading it again.
  final _lines = Expando<(List<Stroke>, InkReading)>();

  static Future<InkReading> recognizeStrokes(List<Stroke> strokes) async {
    final points = [
      for (final stroke in strokes)
        [for (final p in inkPointsOf(stroke)) Point(p.dx, p.dy)],
    ];
    return InkLines(strokes).equalsSigns.isEmpty
        ? await MathRecognizer.recognizeSum(points)
        : InkReading(await MathRecognizer.recognize(points));
  }

  void dispose() {
    _isDisposed = true;
    _timer?.cancel();
  }

  /// Call this whenever ink is added to, removed from or moved on [page].
  void onInkChanged(EditorPage page, {Stroke? added}) {
    final answers = MathAnswers.of(page);
    if (!stows.mathAutoSolve.value) {
      _timer?.cancel();
      _changed.clear();
      if (answers.value.isNotEmpty) answers.value = const [];
      return;
    }
    if (added != null) _changed.add(added);
    if (answers.value.isEmpty && added == null) return;

    // Hide outdated answers straight away
    _timer?.cancel();
    _timer = Timer(delay, () => update(page));
    final lines = InkLines(page.strokes);
    final current = _refresh(answers.value, lines);
    if (!listEquals(current, answers.value)) answers.value = current;
  }

  /// Drops answers whose ink has changed, and moves the others if needed.
  List<MathAnswer> _refresh(List<MathAnswer> answers, InkLines lines) {
    final result = <MathAnswer>[];
    for (final answer in answers) {
      for (final sign in lines.equalsSigns) {
        if (!sign.contains(answer.sign.top)) continue;
        if (!listEquals(lines.before(sign), answer.strokes)) continue;
        if (lines.hasInkAfter(sign, answer.box.right)) continue;
        result.add(
          sign.bounds == answer.sign.bounds
              ? answer
              : answer.movedTo(sign, lines.sizeAt(sign)),
        );
      }
    }
    return result;
  }

  final _answeredSigns = Expando<bool>();

  Future<void> _queue = Future.value();

  /// Works out anything new on [page], after any earlier updates.
  @visibleForTesting
  Future<void> update(EditorPage page) =>
      _queue = _queue.then((_) => _update(page));

  Future<void> _update(EditorPage page) async {
    final changed = Set.of(_changed);
    _changed.clear();
    try {
      if (!await _isReady() || _isDisposed) return;
      final answers = MathAnswers.of(page)
        ..onTap = (answer, position) => onTap?.call(page, answer, position);
      final lines = InkLines(page.strokes);
      final result = _refresh(answers.value, lines);
      final values = _Values(this, lines);

      for (final answer in List.of(result)) {
        // The value of a letter might have changed
        final names = answer.calculation?.usedNames;
        if (names != null && names.isEmpty && !answer.isChained) continue;
        final updated = await _solve(values, answer.sign, answer.strokes);
        final index = result.indexOf(answer);
        if (updated == null) {
          result.removeAt(index);
        } else {
          result[index] = updated;
        }
      }

      for (final sign in lines.equalsSigns) {
        if (result.any((answer) => answer.sign.top == sign.top)) continue;
        final strokes = lines.before(sign);
        final room = sign.bounds.right + lines.sizeAt(sign) * 1.2;
        if (strokes.isEmpty || lines.hasInkAfter(sign, room)) continue;
        final kept = _kept[sign.top];
        if (kept != null && listEquals(kept, strokes)) continue;
        final isNew =
            changed.contains(sign.top) ||
            changed.contains(sign.bottom) ||
            strokes.any(changed.contains) ||
            (_answeredSigns[sign.top] ?? false);
        if (!isNew) continue;
        final answer = await _solve(values, sign, strokes);
        _answeredSigns[sign.top] = true;
        if (answer != null) result.add(answer);
      }
      if (_isDisposed) return;
      // More might have been written in the meantime
      answers.value = _refresh(result, InkLines(page.strokes));
    } catch (e, st) {
      log.warning('Could not work out the page', e, st);
    }
  }

  /// Signs whose answer was added to the page, with the ink it was for.
  final _kept = Expando<List<Stroke>>();

  /// Stops showing the answer for [strokes], because it's on the page now.
  void hideAnswer(EditorPage page, List<Stroke> strokes) {
    final answers = MathAnswers.of(page);
    answers.value = [
      for (final answer in answers.value)
        if (listEquals(answer.strokes, strokes))
          ...() {
            _kept[answer.sign.top] = strokes;
            return const <MathAnswer>[];
          }()
        else
          answer,
    ];
  }

  /// Works out every answer on [page] again, e.g. after changing a setting.
  Future<void> recalculate(EditorPage page) {
    final answers = MathAnswers.of(page);
    for (final answer in answers.value) _changed.add(answer.sign.top);
    answers.value = const [];
    return update(page);
  }

  Future<bool> _isReady() async =>
      recognizeInk != recognizeStrokes || await MathRecognizer.isDownloaded();

  static final _digit = RegExp(r'\d');

  /// Returns null if this isn't a sum, e.g. for ordinary algebra.
  Future<MathAnswer?> _solve(
    _Values values,
    EqualsSign sign,
    List<Stroke> strokes,
  ) async {
    final lines = values.lines;
    final previous = lines.signBefore(sign);

    // In `2 + 3 = 5 × 2 =`, only read what's after the first equals sign
    final sum = previous == null
        ? strokes
        : [
            for (final stroke in strokes)
              if (!previous.contains(stroke) &&
                  stroke.lowQualityPath.getBounds().center.dx >
                      previous.bounds.right)
                stroke,
          ];
    if (sum.isEmpty) return null;

    var reading = await _read(sign.top, sum);
    bool isChained = false;
    if (previous != null && Calculator.continuesPrevious(reading.latex)) {
      final before = lines.before(previous);
      final answer = before.isEmpty
          ? null
          : await _solve(values, previous, before);
      final left = sum
          .map((stroke) => stroke.lowQualityPath.getBounds().left)
          .reduce(min);
      final value = answer?.calculation?.value;
      if (value != null && left < answer!.box.right + answer.size * 4) {
        isChained = true;
        reading = InkReading(
          value.toOperandLatex() + reading.latex,
          isUnsure: reading.isUnsure || answer.isUnsure,
        );
      }
    }

    final latex = reading.latex;
    Calculation? calculation;
    try {
      calculation = await calculateWith(values._lookUp(sign), latex);
    } on UnknownValueException {
      if (!Calculator.looksLikeCalculation(latex)) return null;
    } on CalculatorException catch (e) {
      log.fine('Could not work out $latex: $e');
      if (!_digit.hasMatch(latex)) return null;
    }
    return MathAnswer(
      sign: sign,
      strokes: strokes,
      reading: reading,
      size: lines.sizeAt(sign),
      calculation: calculation,
      isChained: isChained,
    );
  }

  Future<InkReading> _read(Stroke key, List<Stroke> strokes) async {
    final known = _lines[key];
    if (known != null && listEquals(known.$1, strokes)) return known.$2;
    final reading = await recognizeInk(strokes);
    _lines[key] = (strokes, reading);
    return reading;
  }

  /// Calculates [latex], only reading the page's values if it needs them.
  static Future<Calculation> calculateWith(
    Future<Map<String, CalcNumber>> Function() values,
    String latex,
  ) async {
    final useDegrees = stows.mathUseDegrees.value;
    try {
      // Letters might have a value on the page, so don't guess yet
      return Calculator(
        useDegrees: useDegrees,
      ).calculate(latex, canGuess: false);
    } on UnknownValueException {
      return Calculator(
        useDegrees: useDegrees,
        values: await values(),
      ).calculate(latex);
    }
  }

  /// Every value like `m = 5` on [page].
  Future<Map<String, CalcNumber>> valuesOn(EditorPage page) =>
      _Values(this, InkLines(page.strokes))._lookUp(null)();
}

/// Reads the lines on a page that give a value to a letter.
class _Values {
  new(this.calculator, this.lines);

  final LiveCalculator calculator;
  final InkLines lines;

  /// More strokes than this isn't a name like `v_0`.
  static const _longestName = 6;

  /// The values written before [sign], or on the whole page if it's null.
  Future<Map<String, CalcNumber>> Function() _lookUp(EqualsSign? sign) =>
      () async {
        final values = <String, CalcNumber>{};
        for (final other in lines.equalsSigns) {
          if (sign != null && other.contains(sign.top)) break;
          final name = lines.before(other), value = lines.after(other);
          if (name.isEmpty || name.length > _longestName || value.isEmpty) {
            continue;
          }
          final InkReading(:latex) = await calculator._read(other.top, [
            ...name,
            other.top,
            other.bottom,
            ...value,
          ]);
          final assignment = Calculator.parseAssignment(latex);
          if (assignment == null) continue;
          try {
            values[assignment.$1] = Calculator(
              values: values,
              useDegrees: stows.mathUseDegrees.value,
            ).calculate(assignment.$2).value;
          } on CalculatorException catch (e) {
            LiveCalculator.log.fine('No value from $latex: $e');
          }
        }
        return values;
      };
}
