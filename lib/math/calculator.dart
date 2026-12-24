import 'dart:math' as math;

import 'package:saber/math/integration.dart';

/// Something the calculator can't work out, with a message for the user.
class CalculatorException implements Exception {
  const new(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The expression uses a letter that has no value.
class UnknownValueException extends CalculatorException {
  new(this.name) : super("$name doesn't have a value on this page");
  final String name;
}

/// A number that stays an exact fraction for as long as possible,
/// so that long sums don't pick up rounding errors.
class CalcNumber {
  new exact(BigInt numerator, [BigInt? denominator]) {
    var d = denominator ?? BigInt.one;
    if (d == BigInt.zero) throw const CalculatorException("Can't divide by 0");
    var n = numerator;
    if (d.isNegative) {
      n = -n;
      d = -d;
    }
    final divisor = n.gcd(d);
    if (divisor > BigInt.one) {
      n ~/= divisor;
      d ~/= divisor;
    }
    if (n.bitLength > _maxBits || d.bitLength > _maxBits) {
      _numerator = _denominator = null;
      _approximate = _checked(_divide(n, d));
    } else {
      _numerator = n;
      _denominator = d;
      _approximate = _divide(n, d);
    }
  }
  new approximate(double value)
    : _numerator = null,
      _denominator = null,
      _approximate = _checked(value);
  factory fromInt(int value) => CalcNumber.exact(BigInt.from(value));

  /// Parses a plain decimal, e.g. `12.50`.
  factory parse(String text) {
    final parts = text.split('.');
    if (parts.length > 2 || text == '.') {
      throw CalculatorException("$text isn't a number");
    }
    final decimals = parts.length == 2 ? parts[1] : '';
    return CalcNumber.exact(
      BigInt.parse('0${parts[0]}$decimals'),
      BigInt.from(10).pow(decimals.length),
    );
  }

  static const _maxBits = 4000;

  late final BigInt? _numerator, _denominator;
  late final double _approximate;

  static double _checked(double value) {
    if (value.isNaN) throw const CalculatorException("This isn't defined");
    if (value.isInfinite) {
      throw const CalculatorException('This is too big to work out');
    }
    return value;
  }

  static double _divide(BigInt n, BigInt d) {
    // Shrink huge numbers together, so that neither becomes infinite.
    final shift = math.max(n.bitLength, d.bitLength) - 1000;
    if (shift <= 0) return n.toDouble() / d.toDouble();
    return (n >> shift).toDouble() / (d >> shift).toDouble();
  }

  bool get isExact => _numerator != null;
  bool get isInteger => isExact && _denominator == BigInt.one;
  bool get isZero => isExact ? _numerator == BigInt.zero : _approximate == 0;
  double toDouble() => _approximate;
  BigInt get numerator => _numerator!;
  BigInt get denominator => _denominator!;

  CalcNumber operator -() => isExact
      ? CalcNumber.exact(-numerator, denominator)
      : CalcNumber.approximate(-_approximate);

  CalcNumber operator +(CalcNumber other) => isExact && other.isExact
      ? CalcNumber.exact(
          numerator * other.denominator + other.numerator * denominator,
          denominator * other.denominator,
        )
      : CalcNumber.approximate(_approximate + other._approximate);

  CalcNumber operator -(CalcNumber other) => this + -other;

  CalcNumber operator *(CalcNumber other) => isExact && other.isExact
      ? CalcNumber.exact(
          numerator * other.numerator,
          denominator * other.denominator,
        )
      : CalcNumber.approximate(_approximate * other._approximate);

  CalcNumber operator /(CalcNumber other) {
    if (other.isZero) throw const CalculatorException("Can't divide by 0");
    return isExact && other.isExact
        ? CalcNumber.exact(
            numerator * other.denominator,
            denominator * other.numerator,
          )
        : CalcNumber.approximate(_approximate / other._approximate);
  }

  CalcNumber power(CalcNumber exponent) {
    if (isZero && exponent.toDouble() < 0) {
      throw const CalculatorException("Can't divide by 0");
    }
    if (isExact && exponent.isInteger) {
      final size = math.max(numerator.bitLength, denominator.bitLength);
      final n = exponent.numerator.abs();
      if (n.bitLength < 31 && size * n.toInt() <= _maxBits) {
        final result = CalcNumber.exact(
          numerator.pow(n.toInt()),
          denominator.pow(n.toInt()),
        );
        return exponent.numerator.isNegative
            ? CalcNumber.fromInt(1) / result
            : result;
      }
    }
    if (exponent.isExact &&
        exponent.denominator > BigInt.one &&
        exponent.denominator < BigInt.from(100)) {
      // Keep results like 8^(2/3) exact, and allow (-8)^(1/3)
      final base = root(exponent.denominator.toInt());
      if (base.isExact || _approximate < 0) {
        return base.power(CalcNumber.exact(exponent.numerator));
      }
    }
    return CalcNumber.approximate(
      math.pow(_approximate, exponent._approximate).toDouble(),
    );
  }

  CalcNumber root(int degree) {
    if (degree < 1) throw const CalculatorException("This isn't defined");
    final isNegative = _approximate < 0;
    if (isNegative && degree.isEven) {
      throw const CalculatorException("Can't take an even root of a negative");
    }
    if (isExact) {
      final n = _exactRoot(numerator.abs(), degree);
      final d = _exactRoot(denominator, degree);
      if (n != null && d != null) {
        return CalcNumber.exact(isNegative ? -n : n, d);
      }
    }
    final size = _approximate.abs();
    final result = degree == 2
        ? math.sqrt(size)
        : math.pow(size, 1 / degree).toDouble();
    return CalcNumber.approximate(isNegative ? -result : result);
  }

  static BigInt? _exactRoot(BigInt value, int degree) {
    if (value < BigInt.two) return value;
    if (degree >= value.bitLength) return null;
    // Binary search for the root
    var low = BigInt.one;
    var high = BigInt.one << (value.bitLength ~/ degree + 1);
    while (low <= high) {
      final middle = (low + high) >> 1;
      final power = middle.pow(degree);
      if (power == value) return middle;
      if (power < value) {
        low = middle + BigInt.one;
      } else {
        high = middle - BigInt.one;
      }
    }
    return null;
  }

  CalcNumber factorial() {
    if (!isInteger || numerator.isNegative) {
      throw const CalculatorException('! needs a whole number');
    }
    if (numerator > BigInt.from(170)) {
      throw const CalculatorException('This is too big to work out');
    }
    var result = BigInt.one;
    for (int i = 2; i <= numerator.toInt(); i++) result *= BigInt.from(i);
    return CalcNumber.exact(result);
  }

  static const _digits = 10;

  /// Whether [toLatex] had to round.
  bool get isRounded {
    if (!isExact) return true;
    var d = denominator;
    for (final prime in [BigInt.two, BigInt.from(5)]) {
      while (d % prime == BigInt.zero) d ~/= prime;
    }
    if (d != BigInt.one) return true;
    final shown = CalcNumber._fromPlain(toPlainText());
    return shown.numerator != numerator || shown.denominator != denominator;
  }

  factory _fromPlain(String text) {
    final isNegative = text.startsWith('-');
    final [mantissa, ...exponent] = text.replaceFirst('-', '').split('e');
    var value = CalcNumber.parse(mantissa);
    if (exponent.isNotEmpty) {
      value *= CalcNumber.fromInt(
        10,
      ).power(CalcNumber.fromInt(int.parse(exponent.first)));
    }
    return isNegative ? -value : value;
  }

  /// The answer as a decimal, like `0.3333333333` or `1.5e21`.
  String toPlainText({int digits = _digits}) {
    if (isZero) return '0';
    if (isInteger && numerator.abs() < BigInt.from(10).pow(15)) {
      return '$numerator';
    }
    final size = _approximate.abs();
    if (size < 1e-300) return '0';
    var scientific = _approximate.toStringAsExponential(digits - 1);
    var [mantissa, exponentText] = scientific.split('e');
    final exponent = int.parse(exponentText);
    if (exponent >= -4 && exponent < digits) {
      return _trimZeros(
        _approximate.toStringAsFixed(
          (digits - 1 - exponent).clamp(0, 20),
        ),
      );
    }
    mantissa = _trimZeros(mantissa);
    return '${mantissa}e$exponent';
  }

  static String _trimZeros(String text) => text.contains('.')
      ? text.replaceFirst(RegExp(r'\.?0+$'), '')
      : text;

  String toLatex() => _toLatex(toPlainText());

  static String _toLatex(String plainText) {
    final [mantissa, ...exponent] = plainText.split('e');
    if (exponent.isEmpty) return mantissa;
    return '$mantissa\\times10^{${exponent.first}}';
  }

  /// This number as part of a longer sum, without losing accuracy.
  String toOperandLatex() {
    final fraction = toFractionLatex();
    final latex = isExact && !isRounded
        ? toLatex()
        : fraction ?? _toLatex(toPlainText(digits: 15));
    return RegExp(r'^[\d.]+$').hasMatch(latex) ? latex : '($latex)';
  }

  /// Like [toFractionLatex], but written as `-1/3`.
  String? toFractionText() =>
      toFractionLatex() == null ? null : '$numerator/$denominator';

  /// The answer as a fraction, or null if that wouldn't be useful.
  String? toFractionLatex() {
    if (!isExact || isInteger) return null;
    if (denominator > BigInt.from(100000) ||
        numerator.abs() > BigInt.from(10000000)) {
      return null;
    }
    final sign = numerator.isNegative ? '-' : '';
    return '$sign\\frac{${numerator.abs()}}{$denominator}';
  }
}

/// The result of a calculation.
class const Calculation({
  required final CalcNumber value,

  /// Whether the answer depends on using degrees or radians.
  required final bool usesAngles,

  /// The letters whose values were used.
  required final Set<String> usedNames,

  /// Things that the user might want to know, e.g. how something was read.
  required final List<String> notes,

  /// Whether a letter was assumed to be a number that looks like it.
  required final bool isGuess,
});

/// A scientific calculator that reads LaTeX. It doesn't do algebra.
class Calculator {
  new({Map<String, CalcNumber>? values, this.useDegrees = true})
    : values = values ?? const {};

  final Map<String, CalcNumber> values;
  final bool useDegrees;

  /// Splits a line like `m = 2 \times 5` into its name and expression.
  /// Returns null if the line doesn't give a value to a letter.
  static (String, String)? parseAssignment(String latex) {
    final sides = latex.split('=');
    if (sides.length < 2) return null;
    final List<String> left;
    try {
      left = _tokenize(sides.first);
    } on CalculatorException {
      return null;
    }
    if (left.isEmpty || !_Parser.isName(left.first)) return null;
    final parser = _Parser(left, const {}, true);
    final name = parser.readName();
    if (!parser.isAtEnd) return null;
    final expression = sides
        .skip(1)
        .lastWhere((side) => side.trim().isNotEmpty, orElse: () => '');
    return expression.isEmpty ? null : (name, expression);
  }

  /// Whether [latex] starts with something like `\times 2`,
  /// so it carries on from the answer before it.
  static bool continuesPrevious(String latex) {
    final List<String> tokens;
    try {
      tokens = _tokenize(latex);
    } on CalculatorException {
      return false;
    }
    if (tokens.length < 2) return tokens.length == 1 && tokens.first == '!';
    return switch (tokens.first) {
      '+' || '-' || r'\times' || r'\div' || '^' || '!' => true,
      'x' || 'X' =>
        _Parser._number.hasMatch(tokens[1]) ||
            tokens[1] == '(' ||
            _digitLookalikes.containsKey(tokens[1]),
      _ => false,
    };
  }

  /// Whether [latex] has something that only makes sense in a calculation.
  static bool looksLikeCalculation(String latex) {
    try {
      return _tokenize(latex).any(
        (token) => token == r'\int' || _Parser._functions.contains(token),
      );
    } on CalculatorException {
      return true;
    }
  }

  /// Works out [latex]. If it has equals signs, like `a = 2 + 3 =`,
  /// this works out the last part that isn't empty.
  ///
  /// If [canGuess], unknown letters can be numbers that were misread.
  Calculation calculate(String latex, {bool canGuess = true}) {
    final parts = latex.split('=').where((part) => part.trim().isNotEmpty);
    if (parts.isEmpty) throw const CalculatorException('Nothing to work out');
    var tokens = _tokenize(parts.last);
    final notes = <String>[
      if (_markedFunction.hasMatch(parts.last))
        'Read as an inverse, like cos⁻¹',
      if (_decimalComma.hasMatch(parts.last))
        'Read the comma as a decimal point',
    ];
    bool isGuess = false;
    while (true) {
      final parser = _Parser(List.of(tokens), values, useDegrees);
      try {
        final value = parser.readAll();
        return Calculation(
          value: value,
          usesAngles: parser.usesAngles,
          usedNames: parser.usedNames,
          notes: [...notes, ...parser.notes],
          isGuess: isGuess,
        );
      } on UnknownValueException catch (e) {
        final digit = _digitLookalikes[e.name];
        if (!canGuess || digit == null) rethrow;
        tokens = _replaceWithDigit(tokens, e.name, digit);
        notes.add('Read ${e.name} as $digit');
        isGuess = true;
      }
    }
  }

  /// Letters that are written like a digit.
  static const _digitLookalikes = {
    'Z': '2', 'O': '0', 'o': '0', 'l': '1', 'I': '1', 'S': '5', 'B': '8', //
  };

  static List<String> _replaceWithDigit(
    List<String> tokens,
    String letter,
    String digit,
  ) {
    final result = <String>[];
    bool joinsNext = false;
    for (final token in tokens) {
      final isLetter = token == letter;
      final isNumber = isLetter || _Parser._number.hasMatch(token);
      final text = isLetter ? digit : token;
      if (isNumber &&
          result.isNotEmpty &&
          _Parser._number.hasMatch(result.last) &&
          (isLetter || joinsNext)) {
        result.last += text;
      } else {
        result.add(text);
      }
      joinsNext = isLetter;
    }
    return result;
  }

  static final _tokenPattern = RegExp(
    r'\\[A-Za-z]+|\\.|\d[\d,]*(?:\.\d*)?|\.\d+|[^\s]',
  );

  /// `0,11` or `1,5`, but not `1,234`.
  static final _decimalComma = RegExp(
    r'(?<![\d,.])(0+,\d+|\d+,(?:\d{1,2}|\d{4,}))(?![\d,.])',
  );

  /// The 1 in a handwritten cos⁻¹ is easily missed,
  /// which leaves a line above or beside the function.
  static final _markedFunction = RegExp(
    r'\\(?:tilde|bar|hat|overline|vec|dot|widetilde|widehat|check)\s*'
    r'\{\s*\\?(sin|cos|tan)\s*\}|\\?(sin|cos|tan)\s*\^\s*(?:-(?=\s*\()|\{\s*-\s*\})',
  );

  /// Commands that only change how something looks.
  static const _ignored = {
    r'\left', r'\right', r'\,', r'\;', r'\!', r'\:', r'\ ', r'\quad', //
    r'\displaystyle', r'\mathrm', r'\mathbf', r'\mathit', r'\text', '~',
  };
  static const _aliases = {
    r'\cdot': r'\times', r'\ast': r'\times', '*': r'\times', //
    r'\bullet': r'\times', '/': r'\div', '−': '-', r'\colon': r'\div',
    ':': r'\div', r'\lbrack': '[', r'\rbrack': ']', r'\{': '(', r'\}': ')',
    '[': '(', ']': ')', r'\vert': '|', r'\mid': '|', r'\dfrac': r'\frac',
    r'\tfrac': r'\frac', r'\%': '%', r'\varphi': r'\phi',
    r'\degree': r'\circ',
  };
  static const _words = [
    'arcsin', 'arccos', 'arctan', 'sinh', 'cosh', 'tanh', //
    'sin', 'cos', 'tan', 'log', 'ln', 'exp',
  ];

  static List<String> _tokenize(String latex) {
    final tokens = <String>[];
    final text = latex
        // `\sqrt[3]{8}` needs its square brackets
        .replaceAllMapped(
          RegExp(r'\\sqrt\s*\[([^\]]*)\]'),
          (match) => '\\root{${match[1]}}',
        )
        .replaceAllMapped(
          RegExp(r'\\(?:operatorname|mathrm|text)\s*\{([A-Za-z]+)\}'),
          (match) => ' ${match[1]} ',
        )
        .replaceAllMapped(
          _markedFunction,
          (match) => '\\${match[1] ?? match[2]}^{-1}',
        )
        .replaceAllMapped(
          _decimalComma,
          (match) => match[0]!.replaceFirst(',', '.'),
        );
    for (final match in _tokenPattern.allMatches(text)) {
      final token = match[0]!;
      if (_ignored.contains(token)) continue;
      if (token.startsWith('.') &&
          tokens.isNotEmpty &&
          _Parser._number.hasMatch(tokens.last)) {
        throw CalculatorException("${tokens.last}$token isn't a number");
      }
      if (RegExp(r'^\d').hasMatch(token)) {
        final digits = token.endsWith(',')
            ? token.substring(0, token.length - 1)
            : token;
        final whole = digits.split('.').first;
        if (whole.contains(',') &&
            !RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(whole)) {
          throw CalculatorException("$token isn't a number");
        }
        tokens.add(digits.replaceAll(',', ''));
      } else {
        tokens.add(_aliases[token] ?? token);
      }
    }

    // Join letters that spell a function, e.g. s, i, n.
    final joined = <String>[];
    int i = 0;
    outer:
    while (i < tokens.length) {
      for (final word in _words) {
        if (_spells(word, tokens, i)) {
          joined.add('\\$word');
          i += word.length;
          continue outer;
        }
      }
      joined.add(tokens[i++]);
    }
    return joined;
  }

  /// What letters are often misread as, in functions like sin.
  static const _letterLookalikes = {
    's': {'S', '5'},
    'i': {'l', 'I', '1', r'\ell', '|', r'\iota', 'j'},
    'c': {'C'},
    'o': {'O', '0', r'\sigma'},
    't': {'T'},
    'l': {'1', 'I', 'L', r'\ell', '|'},
    'g': {'9', 'q'},
    'n': {'N', r'\eta'},
  };

  /// Whether [word] is spelled out in [tokens] from [start].
  static bool _spells(String word, List<String> tokens, int start) {
    final end = start + word.length;
    if (end > tokens.length) return false;
    int exact = 0;
    for (int i = 0; i < word.length; i++) {
      final token = tokens[start + i];
      if (token == word[i]) {
        exact++;
      } else if (!(_letterLookalikes[word[i]]?.contains(token) ?? false)) {
        return false;
      }
    }
    if (exact == word.length) return true;
    // Only accept misread letters if it's clearly used as a function
    return exact > 0 &&
        end < tokens.length &&
        (tokens[end] == '(' || tokens[end] == '^');
  }
}

class _Parser {
  new(this.tokens, this.values, this.useDegrees);

  final List<String> tokens;
  final Map<String, CalcNumber> values;
  final bool useDegrees;
  final notes = <String>[];
  final usedNames = <String>{};
  var usesAngles = false;
  int _position = 0;

  /// How many `|` are open, because opening and closing ones look the same.
  int _openBars = 0;

  static const _functions = {
    r'\sin', r'\cos', r'\tan', r'\sec', r'\csc', r'\cot', //
    r'\arcsin', r'\arccos', r'\arctan', r'\sinh', r'\cosh', r'\tanh',
    r'\ln', r'\log', r'\lg', r'\exp',
  };
  static const _inverses = {
    r'\sin': r'\arcsin', r'\cos': r'\arccos', r'\tan': r'\arctan', //
  };
  static final _greekName = RegExp(
    r'^\\(alpha|beta|gamma|delta|epsilon|varepsilon|eta|theta|kappa|lambda|mu'
    r'|nu|rho|sigma|tau|phi|chi|psi|omega|Delta|Gamma|Theta|Lambda|Sigma|Phi'
    r'|Psi|Omega|ell)$',
  );
  static final _letter = RegExp(r'^[A-Za-z]$');
  static final _number = RegExp(r'^[\d.]');

  static bool isName(String token) =>
      _letter.hasMatch(token) || _greekName.hasMatch(token);

  bool get isAtEnd => _position >= tokens.length;
  String? get _next => isAtEnd ? null : tokens[_position];
  String? get _afterNext =>
      _position + 1 < tokens.length ? tokens[_position + 1] : null;
  bool _take(String token) {
    if (_next != token) return false;
    _position++;
    return true;
  }

  void _expect(String token) {
    if (!_take(token)) {
      throw CalculatorException(
        isAtEnd ? 'This looks unfinished' : "Didn't expect $_next here",
      );
    }
  }

  CalcNumber readAll() {
    final value = _readSum();
    if (!isAtEnd) throw CalculatorException("Didn't expect $_next here");
    return value;
  }

  CalcNumber _readSum() {
    var value = _readProduct();
    while (true) {
      if (_take('+')) {
        value += _readProduct();
      } else if (_take('-')) {
        value -= _readProduct();
      } else {
        return value;
      }
    }
  }

  CalcNumber _readProduct() {
    var value = _readSigned();
    while (true) {
      if (_take(r'\times')) {
        value *= _readSigned();
      } else if (_take(r'\div')) {
        value /= _readSigned();
      } else if (_isTimesLetter()) {
        _position++;
        value *= _readSigned();
      } else if (_startsFactor()) {
        value *= _readPower();
      } else {
        return value;
      }
    }
  }

  /// Handwritten × is often read as the letter x.
  bool _isTimesLetter() {
    if (_next != 'x' && _next != 'X') return false;
    if (values.containsKey(_next)) return false;
    final after = _afterNext;
    return after != null &&
        (_number.hasMatch(after) ||
            Calculator._digitLookalikes.containsKey(after) ||
            after == '(' ||
            after == '-' ||
            after == r'\frac' ||
            after == r'\sqrt');
  }

  CalcNumber _readSigned() {
    if (_take('-')) return -_readSigned();
    if (_take('+')) return _readSigned();
    return _readPower();
  }

  bool _startsFactor() {
    final next = _next;
    if (next == null) return false;
    if (next == '|') return _openBars == 0;
    return _number.hasMatch(next) ||
        next == '(' ||
        next == '{' ||
        next == r'\frac' ||
        next == r'\sqrt' ||
        next == r'\root' ||
        next == r'\pi' ||
        next == r'\int' ||
        _functions.contains(next) ||
        isName(next);
  }

  CalcNumber _readPower() {
    var value = _readAtom();
    while (true) {
      if (_take('!')) {
        value = value.factorial();
      } else if (_take('%')) {
        value /= CalcNumber.fromInt(100);
      } else if (_next == '^') {
        if (_takeDegreeSign()) {
          value = _degreesToAngle(value);
        } else {
          _position++;
          value = value.power(_readArgument());
        }
      } else if (_take(r'\circ')) {
        value = _degreesToAngle(value);
      } else {
        return value;
      }
    }
  }

  /// Takes `^\circ` or `^{\circ}`.
  bool _takeDegreeSign() {
    final rest = tokens.skip(_position + 1).take(3).toList();
    if (rest.isNotEmpty && rest[0] == r'\circ') {
      _position += 2;
      return true;
    }
    if (rest.length == 3 &&
        rest[0] == '{' &&
        rest[1] == r'\circ' &&
        rest[2] == '}') {
      _position += 4;
      return true;
    }
    return false;
  }

  var _hasDegreeSign = false;
  CalcNumber _degreesToAngle(CalcNumber value) {
    _hasDegreeSign = true;
    return value;
  }

  /// Reads `{...}`, or a single symbol like the 2 in `x^2`.
  CalcNumber _readArgument() {
    if (_take('{')) {
      final value = _readSum();
      _expect('}');
      return value;
    }
    final next = _next;
    if (next != null && _number.hasMatch(next) && next.length > 1) {
      // `x^23` means x² × 3
      tokens[_position] = next.substring(1);
      return CalcNumber.parse(next[0]);
    }
    return _readAtom();
  }

  /// A name, with its subscript if it has one, e.g. `v_{0}`.
  String readName() {
    final name = tokens[_position++];
    if (!_take('_')) return name;
    if (!_take('{')) {
      if (isAtEnd) throw const CalculatorException('This looks unfinished');
      return '${name}_${tokens[_position++]}';
    }
    final subscript = StringBuffer();
    while (!isAtEnd && _next != '}') subscript.write(tokens[_position++]);
    _expect('}');
    return '${name}_$subscript';
  }

  CalcNumber _readAtom() {
    final next = _next;
    if (next == null) throw const CalculatorException('This looks unfinished');

    if (_number.hasMatch(next)) {
      _position++;
      final value = CalcNumber.parse(next);
      if (_next == r'\frac' && value.isInteger) return _readMixed(value);
      return value;
    }
    if (_functions.contains(next)) return _readFunction();
    if (isName(next)) {
      final name = readName();
      final value = values[name];
      if (value != null) {
        usedNames.add(name);
        return value;
      }
      if (name == 'e') return CalcNumber.approximate(math.e);
      throw UnknownValueException(name);
    }

    _position++;
    switch (next) {
      case '(':
        final value = _readSum();
        if (!isAtEnd) _expect(')');
        return value;
      case '{':
        final value = _readSum();
        _expect('}');
        return value;
      case '|':
        _openBars++;
        final value = _readSum();
        _expect('|');
        _openBars--;
        return value.toDouble() < 0 ? -value : value;
      case r'\frac':
        final top = _readArgument();
        return top / _readArgument();
      case r'\sqrt':
        return _readArgument().root(2);
      case r'\root':
        final degree = _readArgument();
        final value = _readArgument();
        if (!degree.isInteger || degree.numerator.bitLength > 30) {
          throw const CalculatorException("This isn't defined");
        }
        return value.root(degree.numerator.toInt());
      case r'\pi':
        return CalcNumber.approximate(math.pi);
      case r'\int':
        return _readIntegral();
      default:
        throw CalculatorException("Can't work out $next");
    }
  }

  /// `2\frac{1}{2}` is two and a half, but `2\frac{6}{3}` is 2 × 2.
  CalcNumber _readMixed(CalcNumber whole) {
    final start = _position;
    final t = tokens;
    final isSimple =
        start + 6 < t.length &&
        t[start + 1] == '{' &&
        _number.hasMatch(t[start + 2]) &&
        t[start + 3] == '}' &&
        t[start + 4] == '{' &&
        _number.hasMatch(t[start + 5]) &&
        t[start + 6] == '}';
    if (!isSimple) return whole;
    final top = CalcNumber.parse(t[start + 2]);
    final bottom = CalcNumber.parse(t[start + 5]);
    if (!top.isInteger ||
        !bottom.isInteger ||
        top.isZero ||
        top.numerator >= bottom.numerator) {
      return whole;
    }
    _position += 7;
    notes.add(
      'Read as a mixed number: ${whole.toPlainText()} and '
      '${top.numerator}/${bottom.numerator}. Use × to multiply.',
    );
    return whole + top / bottom;
  }

  /// Reads `_{0}^{1} x dx`, after the integral sign.
  CalcNumber _readIntegral() {
    double? from, to;
    while (_next == '^' || _next == '_') {
      final isTop = _next == '^';
      _position++;
      final value = _readBound();
      if (isTop) {
        to = value;
      } else {
        from = value;
      }
    }
    final (variable, body) = _readIntegrand();
    if (from == null || to == null) {
      throw const CalculatorException('This integral needs its two limits');
    }

    // Calculus always uses radians
    final inner = Map.of(values);
    bool hasAngles = false;
    double evaluate(double x) {
      inner[variable] = CalcNumber.approximate(x);
      final parser = _Parser(List.of(body), inner, false);
      final value = parser.readAll().toDouble();
      hasAngles |= parser.usesAngles;
      usedNames.addAll(parser.usedNames.where((name) => name != variable));
      return value;
    }

    final double area;
    try {
      area = integrate(evaluate, from, to);
    } on IntegrationException {
      throw const CalculatorException("This integral doesn't have an answer");
    }
    if (hasAngles && useDegrees) notes.add('Integrals use radians');
    return _recognizeFraction(area);
  }

  double _readBound() {
    final start = _position;
    final hasBraces = _take('{');
    final isNegative = _take('-');
    if (!isNegative) _take('+');
    if (_take(r'\infty')) {
      if (hasBraces) _expect('}');
      return isNegative ? double.negativeInfinity : double.infinity;
    }
    _position = start;
    if (!hasBraces && _take('-')) return -_readArgument().toDouble();
    return _readArgument().toDouble();
  }

  /// Finds the variable from `dx`, and the tokens that are being integrated.
  (String, List<String>) _readIntegrand() {
    final start = _position;
    int depth = 0, integrals = 0;
    for (int i = start; i < tokens.length; i++) {
      final token = tokens[i];
      if (token == '{' || token == '(') depth++;
      if (token == '}' || token == ')') depth--;
      if (depth < 0) break;
      if (token == r'\int') integrals++;
      if (token != 'd' || i + 1 >= tokens.length || !isName(tokens[i + 1])) {
        continue;
      }
      if (integrals > 0) {
        integrals--;
        continue;
      }
      final variable = tokens[i + 1];
      if (depth == 0) {
        _position = i + 2;
        final body = tokens.sublist(start, i);
        return (variable, body.isEmpty ? ['1'] : body);
      }

      // In `\frac{dx}{x}`, everything up to the end of the fraction counts.
      int end = i + 2;
      while (end < tokens.length) {
        if (tokens[end] == '{' || tokens[end] == '(') depth++;
        if (tokens[end] == '}' || tokens[end] == ')') depth--;
        end++;
        if (depth == 0 && (end >= tokens.length || tokens[end] != '{')) break;
      }
      final isAlone = tokens[i - 1] == '{' && tokens[i + 2] == '}';
      _position = end;
      return (
        variable,
        [
          ...tokens.sublist(start, i),
          if (isAlone) '1',
          ...tokens.sublist(i + 2, end),
        ],
      );
    }
    throw const CalculatorException('This integral needs dx at the end');
  }

  /// Turns 0.33333333333 back into exactly 1/3.
  static CalcNumber _recognizeFraction(double value) {
    if (value.abs() > 1e9) return CalcNumber.approximate(value);
    final tolerance = 3e-12 * math.max(value.abs(), 1e-3);
    for (int denominator = 1; denominator <= 1000; denominator++) {
      final numerator = (value * denominator).roundToDouble();
      if (numerator == 0 && value != 0) continue;
      if ((value - numerator / denominator).abs() <= tolerance) {
        return CalcNumber.exact(
          BigInt.from(numerator),
          BigInt.from(denominator),
        );
      }
    }
    return CalcNumber.approximate(value);
  }

  CalcNumber _readFunction() {
    var name = tokens[_position++];
    CalcNumber? power, base;
    while (_next == '^' || _next == '_') {
      final isPower = _next == '^';
      _position++;
      final value = _readArgument();
      if (isPower) {
        power = value;
      } else {
        base = value;
      }
    }
    if (power != null && power.isExact && power.toDouble() == -1) {
      final inverse = _inverses[name];
      if (inverse == null) {
        throw CalculatorException("Can't work out ${name.substring(1)}⁻¹");
      }
      name = inverse;
      power = null;
    }

    final outerDegreeSign = _hasDegreeSign;
    _hasDegreeSign = false;
    var argument = _readFunctionArgument();
    final hasDegreeSign = _hasDegreeSign;
    _hasDegreeSign = outerDegreeSign;

    CalcNumber result;
    switch (name) {
      case r'\sin' || r'\cos' || r'\tan' || r'\sec' || r'\csc' || r'\cot':
        if (!hasDegreeSign) usesAngles = true;
        result = _trigonometry(name, argument, hasDegreeSign || useDegrees);
      case r'\arcsin' || r'\arccos' || r'\arctan':
        usesAngles = true;
        final x = argument.toDouble();
        final radians = switch (name) {
          r'\arcsin' => math.asin(x),
          r'\arccos' => math.acos(x),
          _ => math.atan(x),
        };
        result = _tidy(useDegrees ? radians * 180 / math.pi : radians);
      case r'\sinh' || r'\cosh' || r'\tanh':
        final x = argument.toDouble();
        final up = math.exp(x), down = math.exp(-x);
        result = CalcNumber.approximate(switch (name) {
          r'\sinh' => (up - down) / 2,
          r'\cosh' => (up + down) / 2,
          _ => x > 300 ? 1 : (x < -300 ? -1 : (up - down) / (up + down)),
        });
      case r'\exp':
        result = CalcNumber.approximate(math.exp(argument.toDouble()));
      default:
        base ??= name == r'\ln' ? null : CalcNumber.fromInt(10);
        if (argument.toDouble() <= 0) {
          throw const CalculatorException('Logs need a positive number');
        }
        if (base == null) {
          result = CalcNumber.approximate(math.log(argument.toDouble()));
        } else {
          if (base.toDouble() <= 0 || base.toDouble() == 1) {
            throw const CalculatorException("This log's base isn't allowed");
          }
          result = _tidy(
            math.log(argument.toDouble()) / math.log(base.toDouble()),
          );
        }
    }
    return power == null ? result : result.power(power);
  }

  /// In `\sin 2\pi + 1` the argument is only `2\pi`.
  CalcNumber _readFunctionArgument() {
    if (_next == '(' || _next == '{' || _next == '|') return _readPower();
    if (_next == '-') return _readSigned();
    var value = _readPower();
    while (_startsFactor() &&
        !_functions.contains(_next) &&
        _next != '(' &&
        !_isTimesLetter()) {
      value *= _readPower();
    }
    return value;
  }

  static CalcNumber _trigonometry(String name, CalcNumber angle, bool degrees) {
    final radians = degrees
        ? angle.toDouble().remainder(360) * math.pi / 180
        : angle.toDouble();
    final sine = _tidy(math.sin(radians)), cosine = _tidy(math.cos(radians));
    final one = CalcNumber.fromInt(1);
    CalcNumber divide(CalcNumber a, CalcNumber b) {
      if (b.isZero) throw const CalculatorException("This isn't defined");
      return a / b;
    }

    return switch (name) {
      r'\sin' => sine,
      r'\cos' => cosine,
      r'\tan' => _tidy(divide(sine, cosine).toDouble()),
      r'\sec' => divide(one, cosine),
      r'\csc' => divide(one, sine),
      _ => divide(cosine, sine),
    };
  }

  /// Turns results like 0.49999999999999994 into exactly 0.5.
  static CalcNumber _tidy(double value) {
    if (value.isNaN || value.isInfinite) return CalcNumber.approximate(value);
    final halves = value * 2;
    final nearest = halves.roundToDouble();
    if (nearest.abs() < 1e9 &&
        (halves - nearest).abs() < 1e-13 * math.max(1, nearest.abs())) {
      return CalcNumber.exact(BigInt.from(nearest), BigInt.two);
    }
    return CalcNumber.approximate(value);
  }
}
