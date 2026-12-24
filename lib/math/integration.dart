import 'dart:math';

/// The function couldn't be integrated accurately, e.g. it goes to infinity.
class IntegrationException implements Exception {
  const new();
}

/// Works out the area under [f] from [a] to [b], which can be infinite.
///
/// This uses tanh-sinh quadrature, which copes with functions that are awkward
/// at the ends, like 1/√x from 0. It throws instead of returning a poor answer.
double integrate(double Function(double x) f, double a, double b) {
  if (a == b) return 0;
  if (a > b) return -integrate(f, b, a);
  return _Integrator(f).integrate(a, b);
}

class _Integrator {
  new(this.f);

  final double Function(double x) f;

  static const _range = 4.0;
  static const _levels = 7;
  static const _maxDepth = 40;
  static const _maxEvaluations = 60000;
  int _evaluations = 0;

  /// Differences smaller than this don't change the final answer.
  double _negligible = 0;

  double integrate(double a, double b) {
    final (value, size) = _finiteOrNot(a, b, 0);
    // Areas that cancel out leave a tiny rounding error
    return value.abs() < 1e-13 * size ? 0 : value;
  }

  (double, double) _finiteOrNot(double a, double b, int depth) {
    final result = _quadrature(a, b);
    if (result != null) return result;
    if (a.isInfinite || b.isInfinite || depth >= _maxDepth) {
      throw const IntegrationException();
    }
    // There might be a corner somewhere, like in |x|
    final middle = (a + b) / 2;
    final left = _finiteOrNot(a, middle, depth + 1);
    final right = _finiteOrNot(middle, b, depth + 1);
    return (left.$1 + right.$1, left.$2 + right.$2);
  }

  /// Returns the area and the area ignoring signs, or null if it's inaccurate.
  (double, double)? _quadrature(double a, double b) {
    double sum = 0, size = 0;

    double term(double t) {
      if (++_evaluations > _maxEvaluations) throw const IntegrationException();
      final u = pi / 2 * _sinh(t), du = pi / 2 * _cosh(t);
      final double x, weight;
      if (a.isFinite && b.isFinite) {
        // Measured from the nearest end, to stay accurate close to it
        final gap = (b - a) / (1 + exp(2 * u.abs()));
        x = t < 0 ? a + gap : b - gap;
        final c = _cosh(u);
        weight = (b - a) / 2 * du / (c * c);
        if (x <= a || x >= b) return 0;
      } else if (a.isFinite) {
        x = a + exp(u);
        weight = du * exp(u);
        if (x <= a) return 0;
      } else if (b.isFinite) {
        x = b - exp(u);
        weight = du * exp(u);
        if (x >= b) return 0;
      } else {
        x = _sinh(u);
        weight = du * _cosh(u);
      }
      final value = f(x) * weight;
      if (value.isNaN || value.isInfinite) throw const IntegrationException();
      return value;
    }

    double ends = 0;
    double step = 1;
    double? previous;
    for (int level = 0; level < _levels; level++) {
      final count = (_range / step).round();
      for (int i = -count; i <= count; i++) {
        // Later levels only add the points in between
        if (level > 0 && i.isEven) continue;
        final value = term(i * step);
        sum += value;
        size += value.abs();
        if (i.abs() == count && level == 0) ends = max(ends, value.abs());
      }
      final result = sum * step;
      if (previous != null &&
          level >= 3 &&
          (result - previous).abs() <=
              max(1e-12 * size * step, _negligible)) {
        // If it's still large at the ends, the real area is infinite
        if (ends > 1e-10 * size * step) return null;
        return (result, size * step);
      }
      previous = result;
      step /= 2;
    }
    if (size == 0) return (0, 0);
    // The first attempt covers everything, so it shows how accurate to be
    if (_negligible == 0) _negligible = 1e-14 * size * step * 2;
    return null;
  }

  static double _sinh(double x) => (exp(x) - exp(-x)) / 2;
  static double _cosh(double x) => (exp(x) + exp(-x)) / 2;
}
