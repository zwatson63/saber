import 'package:flutter_test/flutter_test.dart';
import 'package:saber/math/calculator.dart';

void main() {
  String work(
    String latex, {
    bool degrees = true,
    Map<String, CalcNumber>? values,
  }) => Calculator(
    useDegrees: degrees,
    values: values,
  ).calculate(latex).value.toPlainText();

  final cases = {
    // Long chains, and anything that floating point gets wrong
    '1+2+3+4+5+6+7+8+9+10+11+12+13+14+15': '120',
    r'2\times3\times4\times5\times6\times7\times8': '40320',
    r'12.5+3.75-8.25+19\times2-6\div4+7.1\times3': '65.8',
    '0.1+0.2': '0.3',
    '0.1+0.1+0.1+0.1+0.1+0.1+0.1+0.1+0.1+0.1-1': '0',
    r'1234567\times7654321': '9449772114007',
    '1,234,567+1': '1234568',
    // Order of operations
    r'2+3\times4': '14',
    r'(2+3)\times4': '20',
    r'\left(2+3\right)\cdot4': '20',
    r'100\div5\div2': '10',
    '10-4-3': '3',
    '-2^2': '-4',
    '(-2)^{2}': '4',
    r'5\times-3': '-15',
    '2^{3^{2}}': '512',
    '2(3+4)': '14',
    '(1+2)(3+4)': '21',
    // The model often reads a handwritten × as x
    '12x8': '96',
    '3x4x5+1': '61',
    // Fractions, powers and roots
    r'\frac{1}{3}+\frac{1}{6}': '0.5',
    r'\frac{1}{3}\times3': '1',
    r'\frac{3+5}{2}': '4',
    r'\frac12': '0.5',
    r'2\frac{1}{2}': '2.5',
    r'2\frac{6}{3}': '4',
    r'\sqrt{144}': '12',
    r'\sqrt{2}': '1.414213562',
    r'\sqrt[3]{27}': '3',
    r'8^{\frac{2}{3}}': '4',
    '2^{-3}': '0.125',
    '2^{0.5}': '1.414213562',
    '10^{23}': '1e23',
    r'6.02\times10^{23}\div2': '3.01e23',
    r'1.6\times10^{-19}': '1.6e-19',
    '5!': '120',
    '20%': '0.2',
    '|3-8|': '5',
    r'2|{-3}|': '6',
    // Functions
    r'\sin30': '0.5',
    r'\sin(30)+1': '1.5',
    r'\cos60\sin90': '0.5',
    r'\sin180': '0',
    r'\tan45': '1',
    r'\sin^{2}30+\cos^{2}30': '1',
    r'\sin^{-1}(0.5)': '30',
    r'10\sin30': '5',
    'sin30': '0.5',
    r'\log100': '2',
    r'\log_{2}8': '3',
    r'\ln e': '1',
    r'2\pi': '6.283185307',
    // Integrals
    r'\int_{0}^{1}xdx': '0.5',
    r'\int_0^1x^2dx': '0.3333333333',
    r'\int^{3}_{1}(2x+1)dx': '10',
    r'\int_{1}^{0}xdx': '-0.5',
    r'\int_{0}^{\pi}\sin xdx': '2',
    r'\int_{0}^{2\pi}\sin xdx': '0',
    r'\int_{0}^{\frac{\pi}{2}}\cos^{2}\theta d\theta': '0.7853981634',
    r'\int_{0}^{1}e^{x}dx': '1.718281828',
    r'\int_{1}^{2}\frac{dx}{x}': '0.6931471806',
    r'\int_{1}^{2}\frac{1}{x}\mathrm{d}x': '0.6931471806',
    r'\int_{0}^{1}\frac{1}{\sqrt{x}}dx': '2',
    r'\int_{0}^{1}\sqrt{1-x^{2}}dx': '0.7853981634',
    r'\int_{-1}^{2}|x|dx': '2.5',
    r'\int_{0}^{5}dx': '5',
    r'\int_{-\infty}^{\infty}e^{-x^{2}}dx': '1.772453851',
    r'\int_{1}^{\infty}\frac{1}{x^{2}}dx': '1',
    r'2\int_{0}^{1}xdx+1': '2',
    r'\int_{0}^{1}\int_{0}^{2}xydxdy': '1',
    // How the model reads real handwriting
    'sln(30)': '0.5',
    's1n(30)': '0.5',
    'c0s(60)': '0.5',
    r'\tilde{\cos}(0,5)': '60',
    r'\overline{cos}(0.5)': '60',
    r'\cos^{-}(0.5)': '60',
    'cos^-(0.5)': '60',
    r'\operatorname{sin}(30)': '0.5',
    '1,5+0,25': '1.75',
    '1Z+3': '15',
    '5xZ': '10',
    // Equals signs
    '2+3=': '5',
    'a=2+3=': '5',
    '5+3=8+2=': '10',
  };
  cases.forEach((latex, expected) {
    test('$latex = $expected', () => expect(work(latex), expected));
  });

  test('Radians, and degree signs always win', () {
    expect(work(r'\sin\frac{\pi}{2}', degrees: false), '1');
    expect(work(r'\sin30^{\circ}', degrees: false), '0.5');
    expect(work(r'\sin30^\circ', degrees: false), '0.5');
    expect(
      Calculator().calculate(r'\sin30^{\circ}').usesAngles,
      isFalse,
      reason: "The setting doesn't matter",
    );
    expect(Calculator().calculate(r'\sin30').usesAngles, isTrue);
  });

  test('Values are used by name', () {
    final values = {
      'm': CalcNumber.parse('5'),
      'v_0': CalcNumber.parse('3'),
      'x': CalcNumber.parse('10'),
    };
    expect(work('mv_{0}', values: values), '15');
    expect(work(r'\frac{1}{2}mv_0^{2}', values: values), '22.5');
    expect(work('2x', values: values), '20');
    expect(work('3x4', values: values), '120');
    expect(Calculator(values: values).calculate('2m').usedNames, {'m'});
  });

  test('Assignments', () {
    expect(Calculator.parseAssignment('m=5'), ('m', '5'));
    expect(Calculator.parseAssignment(r'v_{0}=2\times3='), (
      'v_0',
      r'2\times3',
    ));
    expect(Calculator.parseAssignment(r'\theta=30'), (r'\theta', '30'));
    expect(Calculator.parseAssignment('2+3=5'), isNull);
    expect(Calculator.parseAssignment('2m=5'), isNull);
    expect(Calculator.parseAssignment('m='), isNull);
  });

  test('Problems are explained instead of guessed', () {
    for (final latex in [
      r'5\div0',
      r'\frac{1}{2-2}',
      r'\sqrt{-4}',
      r'\tan90',
      r'\log0',
      '2+',
      '(',
      '',
      '1.2.3',
      r'\int2',
      r'\int xdx',
      r'\int_{0}^{1}x',
      r'\int_{0}^{1}\frac{1}{x}dx',
      r'\int_{-1}^{1}\frac{1}{x}dx',
      r'\int_{-1}^{2}\frac{1}{x^{2}}dx',
      r'\int_{1}^{\infty}\frac{1}{x}dx',
      '200!',
      '9^{9^{9}}',
      '{',
      '^2',
    ]) {
      expect(
        () => work(latex),
        throwsA(isA<CalculatorException>()),
        reason: latex,
      );
    }
    expect(() => work('2y'), throwsA(isA<UnknownValueException>()));
  });

  test('Guesses are marked, and real values come first', () {
    expect(Calculator().calculate('1Z+3').isGuess, isTrue);
    expect(Calculator().calculate('12+3').isGuess, isFalse);
    final values = {'S': CalcNumber.parse('7')};
    expect(Calculator(values: values).calculate('S+1').isGuess, isFalse);
    expect(
      () => Calculator().calculate('S+1', canGuess: false),
      throwsA(isA<UnknownValueException>()),
    );
  });

  test('Integrals give exact fractions, in radians', () {
    final third = Calculator().calculate(r'\int_{0}^{1}x^{2}dx');
    expect(third.value.toFractionText(), '1/3');
    final sine = Calculator().calculate(r'\int_{0}^{\pi}\sin xdx');
    expect(sine.usesAngles, isFalse);
    expect(sine.notes, ['Integrals use radians']);
  });

  test('Sums can carry on from the last answer', () {
    for (final latex in ['x2', r'\times2', '+3', '-1', r'\div4', '^{2}', 'xZ']) {
      expect(Calculator.continuesPrevious(latex), isTrue, reason: latex);
    }
    for (final latex in ['2+3', 'x+1', 'm', '(2)', '']) {
      expect(Calculator.continuesPrevious(latex), isFalse, reason: latex);
    }
    String chain(String first, String next) => work(
      Calculator().calculate(first).value.toOperandLatex() + next,
    );
    expect(chain(r'2\times3-1', r'\times2'), '10');
    expect(chain('2-5', '^{2}'), '9');
    expect(chain(r'\frac{1}{3}', r'\times3'), '1');
    expect(chain(r'\sqrt{2}', '^{2}'), '2');
    expect(chain('10^{23}', r'\div10'), '1e22');
  });

  test('Answers can be shown as fractions', () {
    CalcNumber value(String latex) => Calculator().calculate(latex).value;
    expect(value(r'\frac{1}{3}').toFractionLatex(), r'\frac{1}{3}');
    expect(value(r'\frac{1}{3}').isRounded, isTrue);
    expect(value('-0.75').toFractionLatex(), r'-\frac{3}{4}');
    expect(value('-0.75').isRounded, isFalse);
    expect(value('4').toFractionLatex(), isNull);
    expect(value(r'\sqrt{2}').toFractionLatex(), isNull);
    expect(value('10^{23}').toLatex(), r'1\times10^{23}');
  });
}
