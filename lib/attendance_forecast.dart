import 'dart:math' as math;

import 'attendance_history.dart';
import 'ml_math.dart';

/// Feature 1: attendance forecast and "will I drop below the threshold?" risk.
///
/// Model: a recency-weighted Beta-Binomial (Bayesian) model of the per-hour
/// absence probability of ONE course.
///
///  * Every pair of consecutive snapshots is one observation: of the `dHeld`
///    new hours, `dAbsent` were missed.
///  * Observations are weighted by 0.5^(age / half-life), so recent behaviour
///    counts more than old behaviour (this is the "learning" part: the model
///    adapts as new snapshots arrive).
///  * A weak prior centred on the course's cumulative absence rate keeps the
///    estimate sane when there is little data.
///  * Future absences over the next `hoursAhead` hours follow a Beta-Binomial
///    distribution, which gives the probability of ending under the threshold
///    and a 95% worst case, not just a single number.
///
/// Pure Dart (no Flutter, no storage). All quantities are credit HOURS.

const double kForecastHalfLifeDays = 14;

/// Strength of the prior, in pseudo-hours.
const double kPriorStrengthHours = 6;

const int kDefaultHorizonDays = 28;

/// Used only when the history is too short to estimate how fast hours accrue.
const int kFallbackHoursAhead = 12;

const int kMaxHoursAhead = 300;

enum ForecastConfidence { low, medium, good }

enum ForecastRisk { low, moderate, high }

class CourseForecast {
  const CourseForecast({
    required this.course,
    required this.threshold,
    required this.currentPercent,
    required this.absenceRate,
    required this.hoursAhead,
    required this.hoursAheadIsAssumed,
    required this.expectedPercent,
    required this.worstCasePercent,
    required this.probBelowThreshold,
    required this.trendPerWeek,
    required this.confidence,
    required this.effectiveHours,
  });

  final String course;
  final int threshold;
  final double currentPercent;

  /// Estimated chance of missing any one future hour, 0 to 1.
  final double absenceRate;

  /// How many more hours the forecast looks ahead.
  final int hoursAhead;
  final bool hoursAheadIsAssumed;

  /// Expected attendance after [hoursAhead] more hours.
  final double expectedPercent;

  /// Attendance you would end with in the unlucky 5% of cases.
  final double worstCasePercent;

  /// Probability of finishing below the threshold, 0 to 1.
  final double probBelowThreshold;

  /// Linear trend of the attendance percentage, in points per week (null when
  /// fewer than 3 snapshots).
  final double? trendPerWeek;

  final ForecastConfidence confidence;

  /// Recency-weighted number of hours the estimate is based on.
  final double effectiveHours;

  ForecastRisk get risk => probBelowThreshold >= 0.5
      ? ForecastRisk.high
      : probBelowThreshold >= 0.2
      ? ForecastRisk.moderate
      : ForecastRisk.low;

  String get summary {
    final p = (probBelowThreshold * 100).round();
    return '$course: expected ${expectedPercent.toStringAsFixed(1)}% after '
        '$hoursAhead more hrs, $p% chance of finishing under $threshold%.';
  }
}

class _Point {
  const _Point(this.at, this.attended, this.held);
  final DateTime at;
  final int attended;
  final int held;

  int get absent => held > attended ? held - attended : 0;
  double get percent => held == 0 ? 0 : attended * 100 / held;
}

class _Step {
  const _Step(this.at, this.dHeld, this.dAbsent);
  final DateTime at;
  final int dHeld;
  final int dAbsent;
}

List<_Point> _series(List<AttendanceSnapshot> history, String course) {
  final out = <_Point>[];
  for (final s in history) {
    for (final c in s.courses) {
      if (c.name == course) {
        out.add(_Point(s.takenAt, c.attended, c.held));
        break;
      }
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

List<_Step> _steps(List<_Point> pts) {
  final out = <_Step>[];
  for (var i = 1; i < pts.length; i++) {
    final dHeld = pts[i].held - pts[i - 1].held;
    if (dHeld <= 0) continue; // nothing new (or a data error): no evidence
    var dAbs = pts[i].absent - pts[i - 1].absent;
    if (dAbs < 0) dAbs = 0;
    if (dAbs > dHeld) dAbs = dHeld;
    out.add(_Step(pts[i].at, dHeld, dAbs));
  }
  return out;
}

double _days(Duration d) => d.inMinutes / 1440.0;

/// Forecast for one course by name (as in [CourseSnapshot.name]).
///
/// [hoursAhead]: how many more hours will be held before the point you care
/// about (end of semester). If null it is estimated from how fast hours were
/// added in the past, over [horizonDays].
/// Returns null if the course has no data yet.
CourseForecast? forecastCourse(
  List<AttendanceSnapshot> history,
  String course, {
  int threshold = 80,
  int? hoursAhead,
  int horizonDays = kDefaultHorizonDays,
  double halfLifeDays = kForecastHalfLifeDays,
}) {
  final pts = _series(history, course);
  if (pts.isEmpty || pts.last.held <= 0) return null;
  final last = pts.last;
  final steps = _steps(pts);

  // --- Learn the absence rate (Beta posterior) ---------------------------
  final cumRate = (last.absent / last.held).clamp(0.02, 0.98).toDouble();
  var a = kPriorStrengthHours * cumRate;
  var b = kPriorStrengthHours * (1 - cumRate);
  var effective = 0.0;
  for (final s in steps) {
    final age = _days(last.at.difference(s.at));
    final w = age <= 0 ? 1.0 : math.pow(0.5, age / halfLifeDays).toDouble();
    a += w * s.dAbsent;
    b += w * (s.dHeld - s.dAbsent);
    effective += w * s.dHeld;
  }
  final rate = a / (a + b);

  // --- How many more hours? ----------------------------------------------
  var assumed = false;
  int n;
  if (hoursAhead != null) {
    n = hoursAhead;
  } else {
    final span = _days(last.at.difference(pts.first.at));
    final accrued = last.held - pts.first.held;
    if (span >= 3 && accrued > 0) {
      n = (accrued / span * horizonDays).round();
    } else {
      n = kFallbackHoursAhead;
      assumed = true;
    }
  }
  n = n.clamp(0, kMaxHoursAhead).toInt();

  // --- Distribution of future absences ------------------------------------
  final pmf = betaBinomialPmf(a, b, n);
  final expectedAbsent = n * rate;
  final finalHeld = last.held + n;
  double pct(num absentFuture) =>
      (last.attended + n - absentFuture) * 100 / finalHeld;

  // 95% worst case: smallest k with P(K <= k) >= 0.95.
  var cdf = 0.0;
  var kWorst = n;
  for (var k = 0; k <= n; k++) {
    cdf += pmf[k];
    if (cdf >= 0.95) {
      kWorst = k;
      break;
    }
  }

  // P(final attendance < threshold) = P(K > maxK), all in whole numbers.
  final num100 = 100 * (last.attended + n) - threshold * finalHeld;
  final maxK = num100 < 0 ? -1 : num100 ~/ 100;
  double pBelow;
  if (maxK < 0) {
    pBelow = 1;
  } else if (maxK >= n) {
    pBelow = 0;
  } else {
    var safe = 0.0;
    for (var k = 0; k <= maxK; k++) {
      safe += pmf[k];
    }
    pBelow = (1 - safe).clamp(0.0, 1.0).toDouble();
  }

  // --- Simple linear trend of the percentage (for display) ---------------
  double? trend;
  if (pts.length >= 3) {
    final t0 = pts.first.at;
    final fit = fitLine(
      [for (final p in pts) _days(p.at.difference(t0))],
      [for (final p in pts) p.percent],
    );
    if (fit != null) trend = fit.slope * 7;
  }

  return CourseForecast(
    course: course,
    threshold: threshold,
    currentPercent: last.percent,
    absenceRate: rate,
    hoursAhead: n,
    hoursAheadIsAssumed: assumed,
    expectedPercent: pct(expectedAbsent),
    worstCasePercent: pct(kWorst),
    probBelowThreshold: pBelow,
    trendPerWeek: trend,
    confidence: effective < 6
        ? ForecastConfidence.low
        : effective < 18
        ? ForecastConfidence.medium
        : ForecastConfidence.good,
    effectiveHours: effective,
  );
}

/// Forecasts every course in the newest snapshot, riskiest first.
List<CourseForecast> forecastAll(
  List<AttendanceSnapshot> history, {
  int threshold = 80,
  Map<String, int>? hoursAheadByCourse,
  int horizonDays = kDefaultHorizonDays,
}) {
  if (history.isEmpty) return const [];
  final sorted = [...history]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  final out = <CourseForecast>[];
  for (final c in sorted.last.courses) {
    final f = forecastCourse(
      sorted,
      c.name,
      threshold: threshold,
      hoursAhead: hoursAheadByCourse?[c.name],
      horizonDays: horizonDays,
    );
    if (f != null) out.add(f);
  }
  out.sort((x, y) => y.probBelowThreshold.compareTo(x.probBelowThreshold));
  return out;
}

// ---------------------------------------------------------------------------
// Evaluation (put this table in the FYP report)
// ---------------------------------------------------------------------------

class ForecastBacktest {
  const ForecastBacktest({
    required this.samples,
    required this.modelMae,
    required this.baselineMae,
  });

  /// Number of (course, cut-off) predictions that were scored.
  final int samples;

  /// Mean absolute error of this model, in percentage points.
  final double modelMae;

  /// Same for the naive baseline "attendance stays where it is now".
  final double baselineMae;

  bool get beatsBaseline => samples > 0 && modelMae < baselineMae;
}

/// Walk-forward test: pretend it is the time of snapshot i, forecast the
/// attendance at the LAST snapshot, and compare with what really happened.
/// Needs a history of at least 4 snapshots per course to score anything.
ForecastBacktest backtestForecast(
  List<AttendanceSnapshot> history, {
  double halfLifeDays = kForecastHalfLifeDays,
}) {
  if (history.length < 4) {
    return const ForecastBacktest(samples: 0, modelMae: 0, baselineMae: 0);
  }
  final sorted = [...history]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  final names = {for (final c in sorted.last.courses) c.name};
  var samples = 0;
  var modelErr = 0.0;
  var baseErr = 0.0;

  for (final name in names) {
    final pts = _series(sorted, name);
    if (pts.length < 4) continue;
    final actual = pts.last.percent;
    for (var cut = 2; cut <= pts.length - 2; cut++) {
      final ahead = pts.last.held - pts[cut].held;
      if (ahead <= 0) continue;
      final f = forecastCourse(
        sorted.where((s) => !s.takenAt.isAfter(pts[cut].at)).toList(),
        name,
        hoursAhead: ahead,
        halfLifeDays: halfLifeDays,
      );
      if (f == null) continue;
      modelErr += (f.expectedPercent - actual).abs();
      baseErr += (pts[cut].percent - actual).abs();
      samples++;
    }
  }
  if (samples == 0) {
    return const ForecastBacktest(samples: 0, modelMae: 0, baselineMae: 0);
  }
  return ForecastBacktest(
    samples: samples,
    modelMae: modelErr / samples,
    baselineMae: baseErr / samples,
  );
}
