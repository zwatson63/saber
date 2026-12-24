import 'dart:math';

import 'package:saber/math/ink_features.dart';

/// What some handwriting was read as.
class const InkReading(
  final String latex, {

  /// Whether different ways of reading it disagreed.
  final bool isUnsure = false,
});

/// Reads tokens from ink, from left to right or right to left.
abstract interface class TokenReader {
  Future<List<String>> read(List<List<InkPoint>> strokes);
  Future<List<String>> readBackwards(List<List<InkPoint>> strokes);

  /// How well [tokens] fit the ink. Higher is better.
  Future<double> score(List<List<InkPoint>> strokes, List<String> tokens);
}

/// Reads long sums carefully.
///
/// The model sometimes skips a number when a sum repeats itself, e.g.
/// 12+5+5+21. That would give a wrong answer, so this also reads the sum in
/// short pieces, and counts the symbols on the page.
class SumReader {
  const new(this.reader);

  final TokenReader reader;

  static const _pieceLength = 7;
  static const _shortPieceLength = 4;

  /// Returns the tokens, and whether they might be wrong.
  Future<(List<String>, bool)> read(List<List<InkPoint>> ink) async {
    // The model expects sums to be written from left to right, but parts of
    // them can be corrected or added later.
    final strokes = [
      for (final column in columnsOf(ink))
        for (final i in column.toList()..sort()) ink[i],
    ];
    final columns = columnsOf(strokes);
    bool isComplete(List<String> tokens) =>
        countSymbols(tokens) >= columns.length;

    final whole = await reader.read(strokes);
    var pieces = split(strokes, columns, _pieceLength);
    if (pieces.length == 1) {
      if (isComplete(whole)) return (whole, false);
      pieces = split(strokes, columns, _shortPieceLength);
      if (pieces.length == 1) return (whole, false);
    }

    final joined = <String>[];
    for (final piece in pieces) joined.addAll(await reader.read(piece));
    if (_isSame(joined, whole)) return (whole, false);

    final backwards = await reader.readBackwards(strokes);
    final candidates = <List<String>>[];
    for (final tokens in [whole, joined, backwards, merge(whole, joined)]) {
      if (!candidates.any((other) => _isSame(other, tokens))) {
        candidates.add(tokens);
      }
    }
    final complete = candidates.where(isComplete).toList();
    List<String> best = whole;
    double bestScore = double.negativeInfinity;
    for (final tokens in complete.isEmpty ? candidates : complete) {
      final score = await reader.score(strokes, tokens);
      if (score > bestScore) {
        best = tokens;
        bestScore = score;
      }
    }
    return (best, complete.isEmpty);
  }

  static bool _isSame(List<String> a, List<String> b) =>
      a.length == b.length &&
      Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);

  /// Groups strokes that are above, below or touching each other, from left to
  /// right. Each group has at least one symbol in it.
  static List<List<int>> columnsOf(List<List<InkPoint>> strokes) {
    final spans = <(double, double, int)>[];
    final sizes = <double>[];
    for (int i = 0; i < strokes.length; i++) {
      if (strokes[i].isEmpty) continue;
      final xs = strokes[i].map((p) => p.x), ys = strokes[i].map((p) => p.y);
      final left = xs.reduce(min), right = xs.reduce(max);
      spans.add((left, right, i));
      sizes.add(max(ys.reduce(max) - ys.reduce(min), (right - left) / 2));
    }
    if (spans.isEmpty) return const [];
    sizes.sort();
    final margin = sizes[sizes.length ~/ 2] * 0.04;
    spans.sort((a, b) => a.$1.compareTo(b.$1));

    final columns = <List<int>>[];
    double end = double.negativeInfinity;
    for (final (left, right, i) in spans) {
      if (left > end + margin) columns.add([]);
      columns.last.add(i);
      end = max(end, right);
    }
    return columns;
  }

  /// Cuts [strokes] into pieces of about [length] columns, where there's space.
  static List<List<List<InkPoint>>> split(
    List<List<InkPoint>> strokes,
    List<List<int>> columns,
    int length,
  ) {
    final count = (columns.length / length).round();
    if (columns.length <= length * 1.5 || count < 2) return [strokes];

    double leftOf(int c) =>
        columns[c].expand((i) => strokes[i]).map((p) => p.x).reduce(min);
    double rightOf(int c) =>
        columns[c].expand((i) => strokes[i]).map((p) => p.x).reduce(max);

    final cuts = <int>{0, columns.length};
    for (int i = 1; i < count; i++) {
      final ideal = (i * columns.length / count).round();
      int best = ideal;
      double widest = double.negativeInfinity;
      for (
        int c = max(1, ideal - 2);
        c <= min(columns.length - 1, ideal + 2);
        c++
      ) {
        final gap = leftOf(c) - rightOf(c - 1);
        if (gap > widest) {
          widest = gap;
          best = c;
        }
      }
      cuts.add(best);
    }
    final sorted = cuts.toList()..sort();
    return [
      for (int i = 1; i < sorted.length; i++)
        [
          // Keep the order that they were drawn in
          for (final stroke
              in columns
                  .sublist(sorted[i - 1], sorted[i])
                  .expand((column) => column)
                  .toList()
                ..sort())
            strokes[stroke],
        ],
    ];
  }

  static const _notSymbols = {'{', '}', '^', '_'};

  /// How many separate symbols it takes to write [tokens].
  static int countSymbols(List<String> tokens) {
    int count = 0;
    for (final token in tokens) {
      if (_notSymbols.contains(token)) continue;
      count += switch (token) {
        r'\sin' || r'\cos' || r'\tan' || r'\log' => 3,
        r'\ln' => 2,
        _ => 1,
      };
    }
    return count;
  }

  /// Combines two readings: [whole] is better at telling symbols apart,
  /// but [pieces] doesn't skip any.
  static List<String> merge(List<String> whole, List<String> pieces) {
    // The longest common subsequence
    final lengths = [
      for (int i = 0; i <= whole.length; i++)
        List.filled(pieces.length + 1, 0),
    ];
    for (int i = whole.length - 1; i >= 0; i--) {
      for (int j = pieces.length - 1; j >= 0; j--) {
        lengths[i][j] = whole[i] == pieces[j]
            ? lengths[i + 1][j + 1] + 1
            : max(lengths[i + 1][j], lengths[i][j + 1]);
      }
    }

    final result = <String>[];
    final fromWhole = <String>[], fromPieces = <String>[];
    void addDifference() {
      result.addAll(
        fromPieces.length > fromWhole.length ? fromPieces : fromWhole,
      );
      fromWhole.clear();
      fromPieces.clear();
    }

    int i = 0, j = 0;
    while (i < whole.length || j < pieces.length) {
      if (i < whole.length && j < pieces.length && whole[i] == pieces[j]) {
        addDifference();
        result.add(whole[i]);
        i++;
        j++;
      } else if (j >= pieces.length ||
          (i < whole.length && lengths[i + 1][j] >= lengths[i][j + 1])) {
        fromWhole.add(whole[i++]);
      } else {
        fromPieces.add(pieces[j++]);
      }
    }
    addDifference();
    return result;
  }
}
