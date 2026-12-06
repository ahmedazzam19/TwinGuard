import 'dart:math' as math;

/// Small statistics toolbox shared by the ML features.
///
/// Pure Dart, no packages. Everything here is deliberately simple so it can be
/// explained (and defended) in an FYP viva.

double mean(List<double> v) =>
    v.isEmpty ? 0 : v.fold<double>(0, (s, x) => s + x) / v.length;

/// Sample standard deviation (n - 1). 0 for fewer than two values.
double sampleStd(List<double> v) {
  if (v.length < 2) return 0;
  final m = mean(v);
  var s = 0.0;
  for (final x in v) {
    s += (x - m) * (x - m);
  }
  return math.sqrt(s / (v.length - 1));
}

double median(List<double> v) {
  if (v.isEmpty) return 0;
  final s = [...v]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

/// Median absolute deviation (unscaled).
double mad(List<double> v) {
  if (v.isEmpty) return 0;
  final m = median(v);
  return median([for (final x in v) (x - m).abs()]);
}

/// Standard normal CDF (Abramowitz & Stegun 7.1.26, error < 1.5e-7).
double normalCdf(double z) {
  final x = z.abs() / math.sqrt2;
  final t = 1 / (1 + 0.3275911 * x);
  var poly = 1.061405429;
  poly = poly * t - 1.453152027;
  poly = poly * t + 1.421413741;
  poly = poly * t - 0.284496736;
  poly = poly * t + 0.254829592;
  final erfAbs = 1 - poly * t * math.exp(-x * x);
  final erf = z >= 0 ? erfAbs : -erfAbs;
  return 0.5 * (1 + erf);
}

/// Ordinary least squares line y = intercept + slope * x.
class LinearFit {
  const LinearFit({
    required this.slope,
    required this.intercept,
    required this.n,
    required this.residualStd,
    required this.r2,
    required this.xMean,
    required this.sxx,
  });

  final double slope;
  final double intercept;
  final int n;

  /// Standard deviation of the residuals (n - 2 degrees of freedom).
  final double residualStd;

  /// Coefficient of determination, 0 to 1.
  final double r2;
  final double xMean;
  final double sxx;

  double predict(double x) => intercept + slope * x;

  /// Standard deviation of a NEW observation at [x] (prediction interval).
  double predictionStd(double x) {
    if (n < 3 || sxx == 0) return residualStd;
    return residualStd * math.sqrt(1 + 1 / n + (x - xMean) * (x - xMean) / sxx);
  }
}

/// Fits a line. Returns null with fewer than 2 points or when all x are equal.
LinearFit? fitLine(List<double> xs, List<double> ys) {
  final n = xs.length;
  if (n < 2 || ys.length != n) return null;
  final mx = mean(xs);
  final my = mean(ys);
  var sxx = 0.0, sxy = 0.0, syy = 0.0;
  for (var i = 0; i < n; i++) {
    final dx = xs[i] - mx;
    final dy = ys[i] - my;
    sxx += dx * dx;
    sxy += dx * dy;
    syy += dy * dy;
  }
  if (sxx == 0) return null;
  final slope = sxy / sxx;
  final intercept = my - slope * mx;
  var sse = 0.0;
  for (var i = 0; i < n; i++) {
    final e = ys[i] - (intercept + slope * xs[i]);
    sse += e * e;
  }
  final dof = n - 2;
  final resStd = dof > 0 ? math.sqrt(sse / dof) : 0.0;
  final r2 = syy == 0 ? 0.0 : (1 - sse / syy).clamp(0.0, 1.0).toDouble();
  return LinearFit(
    slope: slope,
    intercept: intercept,
    n: n,
    residualStd: resStd,
    r2: r2,
    xMean: mx,
    sxx: sxx,
  );
}

/// P(X = k) for k = 0..n where X ~ Beta-Binomial(n, a, b).
/// Computed with the ratio recurrence, so no gamma functions are needed.
List<double> betaBinomialPmf(double a, double b, int n) {
  final pmf = List<double>.filled(n + 1, 0);
  var p0 = 1.0;
  for (var i = 0; i < n; i++) {
    p0 *= (b + i) / (a + b + i);
  }
  pmf[0] = p0;
  for (var k = 0; k < n; k++) {
    pmf[k + 1] = pmf[k] * ((n - k) * (a + k)) / ((k + 1) * (b + n - k - 1));
  }
  return pmf;
}

/// P(X >= k) for X ~ Binomial(n, p).
double binomialUpperTail(int n, double p, int k) {
  if (k <= 0) return 1;
  if (k > n) return 0;
  final q = 1 - p;
  var pmf = math.pow(q, n).toDouble(); // P(X = 0)
  var cdfBelow = 0.0; // P(X < k)
  for (var i = 0; i < k; i++) {
    cdfBelow += pmf;
    if (q == 0) break;
    pmf = pmf * (n - i) / (i + 1) * (p / q);
  }
  final tail = 1 - cdfBelow;
  return tail < 0 ? 0 : (tail > 1 ? 1 : tail);
}
