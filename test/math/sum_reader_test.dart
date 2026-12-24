import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/math/ink_features.dart';
import 'package:saber/math/sum_reader.dart';

/// Every symbol is one stroke, whose first y coordinate is its character.
class _FakeReader implements TokenReader {
  new({required this.wholeReading});

  final String wholeReading;
  late final int length;

  static List<List<InkPoint>> write(String text) => [
    for (int i = 0; i < text.length; i++)
      [
        Point(i * 30.0, text.codeUnitAt(i).toDouble()),
        Point(i * 30.0 + 20, text.codeUnitAt(i) + 30.0),
      ],
  ];

  @override
  Future<List<String>> read(List<List<InkPoint>> strokes) async =>
      strokes.length == length
      ? wholeReading.split('')
      : [for (final s in strokes) String.fromCharCode(s.first.y.round())];

  @override
  Future<List<String>> readBackwards(List<List<InkPoint>> strokes) =>
      read(strokes);

  @override
  Future<double> score(List<List<InkPoint>> strokes, List<String> tokens) async =>
      -tokens.length.toDouble();
}

void main() {
  Future<(String, bool)> read(String ink, {required String whole}) async {
    final reader = _FakeReader(wholeReading: whole)..length = ink.length;
    final (tokens, isUnsure) = await SumReader(
      reader,
    ).read(_FakeReader.write(ink));
    return (tokens.join(), isUnsure);
  }

  test('Skipped numbers are found again', () async {
    const ink = '3+7+12+5+5+21+4';
    expect(await read(ink, whole: '3+7+12+5+21+4'), (ink, false));
  });

  test('Short and matching sums are used as they are', () async {
    expect(await read('2+3', whole: '2+3'), ('2+3', false));
    const long = '1+2+3+4+5+6+7+8+9';
    expect(await read(long, whole: long), (long, false));
  });

  test('merge takes missing symbols from the pieces', () {
    List<String> merge(String a, String b) =>
        SumReader.merge(a.split(''), b.split(''));
    expect(merge('1+5+2', '1+5+5+2').join(), '1+5+5+2');
    expect(merge('27-5+5', '27x5+5+5').join(), '27-5+5+5');
    expect(merge('12', '12').join(), '12');
    expect(merge('', '12').join(), '12');
  });

  test('columnsOf groups strokes above each other', () {
    List<InkPoint> line(double x0, double x1, double y) => [
      Point(x0, y),
      Point(x1, y + 1),
    ];
    // A fraction, then two separate symbols
    final columns = SumReader.columnsOf([
      line(5, 15, 0),
      line(0, 20, 20),
      line(5, 15, 40),
      line(30, 50, 20),
      line(60, 80, 20),
    ]);
    expect(columns, [
      [1, 0, 2],
      [3],
      [4],
    ]);
  });
}
