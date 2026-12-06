import 'dart:math' as math;

import 'academic_record.dart';
import 'ml_math.dart';

/// Feature 2: next-semester GPA prediction and CGPA projection.
///
/// Model: linear regression of semester GPA on semester number, SHRUNK toward
/// the recent average. With only a handful of semesters a raw trend line
/// over-reacts, so the final prediction is
///
///     w * regression + (1 - w) * recentMean,   w = r2 * min(1, (n - 2) / 4)
///
/// i.e. the trend is trusted only as far as it actually fits the data and
/// as far as there are enough semesters. The prediction interval comes from
/// the regression residuals (80% interval, +/- 1.2816 sd).
///
/// Pure Dart (no Flutter, no storage).

/// z value of an 80% two-sided interval.
const double kZ80 = 1.2816;

/// Spread assumed when there are too few semesters to measure one.
const double kDefaultGpaStd = 0.40;

/// Credit hours assumed for the coming semester when none are known.
const double kDefaultSemesterCredits = 15;

enum GpaConfidence { low, medium, good }

class GpaForecast {
  const GpaForecast({
    required this.predictedGpa,
    required this.lowGpa,
    required this.highGpa,
    required this.std,
    required this.trendPerSemester,
    required this.r2,
    required this.semestersUsed,
    required this.semesterCredits,
    required this.cgpaNow,
    required this.cgpaMid,
    required this.cgpaLow,
    required this.cgpaHigh,
    required this.confidence,
    required this.creditsCounted,
    required this.qualityPoints,
    required this.forCurrentSemester,
    required this.creditsAssumed,
  });

  final double predictedGpa;

  /// 80% prediction interval for the next semester GPA, kept inside 0..4.
  final double lowGpa;
  final double highGpa;
  final double std;

  /// Slope of the fitted line (GPA points per semester); null if < 2 semesters.
  final double? trendPerSemester;
  final double r2;
  final int semestersUsed;
  final double semesterCredits;

  final double cgpaNow;

  /// CGPA after the coming semester if the GPA is [predictedGpa] / low / high.
  final double cgpaMid;
  final double cgpaLow;
  final double cgpaHigh;
  final GpaConfidence confidence;

  final double creditsCounted;
  final double qualityPoints;

  /// True when the record has a semester in progress: the prediction is for
  /// THAT semester (so [cgpaMid] is the expected final CGPA after it).
  /// False when every semester is graded: the prediction is for the next one.
  final bool forCurrentSemester;

  /// True when the credit hours were not known and [kDefaultSemesterCredits]
  /// was assumed.
  final bool creditsAssumed;

  /// Probability (0..1) of reaching CGPA [target] after the coming semester,
  /// assuming the semester GPA is Normal(predictedGpa, std) clipped to 0..4.
  double probabilityOfReaching(double target) {
    final needed =
        (target * (creditsCounted + semesterCredits) - qualityPoints) /
        semesterCredits;
    if (needed <= 0) return 1;
    if (needed > 4.0 + 1e-9) return 0;
    if (std <= 1e-9) return predictedGpa >= needed ? 1 : 0;
    return 1 - normalCdf((needed - predictedGpa) / std);
  }

  String get summary =>
      'Predicted next GPA ${predictedGpa.toStringAsFixed(2)} '
      '(${lowGpa.toStringAsFixed(2)} to ${highGpa.toStringAsFixed(2)}), '
      'CGPA would become ${cgpaMid.toStringAsFixed(2)}.';
}

/// Predicts the next semester from the graded semesters in [record].
///
/// [semesterCredits]: credit hours of the coming semester. Defaults to the
/// semester in progress ([AcademicRecord.currentCredits]) or, if there is
/// none, [kDefaultSemesterCredits]. Returns null when there are no graded
/// semesters at all.
GpaForecast? predictNextGpa(AcademicRecord record, {double? semesterCredits}) {
  final trend = record.trend;
  if (trend.isEmpty) return null;

  final ys = [for (final t in trend) t.gpa];
  final xs = [for (var i = 0; i < ys.length; i++) i.toDouble()];
  final n = ys.length;
  final nextX = n.toDouble();

  final recent = ys.length > 3 ? ys.sublist(ys.length - 3) : ys;
  final recentMean = mean(recent);

  double predicted = recentMean;
  double std = kDefaultGpaStd;
  double r2 = 0;
  double? slope;

  final fit = n >= 3 ? fitLine(xs, ys) : null;
  if (fit != null) {
    slope = fit.slope;
    r2 = fit.r2;
    final w = fit.r2 * math.min(1.0, (n - 2) / 4);
    predicted = w * fit.predict(nextX) + (1 - w) * recentMean;
    // Blend measured and default spread so 3 semesters cannot claim certainty.
    final measured = fit.predictionStd(nextX);
    final k = math.min(1.0, (n - 2) / 4);
    std = k * measured + (1 - k) * kDefaultGpaStd;
    std = std.clamp(0.10, 1.0).toDouble();
  } else if (n == 2) {
    slope = ys[1] - ys[0];
  }

  predicted = predicted.clamp(0.0, 4.0).toDouble();
  final low = (predicted - kZ80 * std).clamp(0.0, 4.0).toDouble();
  final high = (predicted + kZ80 * std).clamp(0.0, 4.0).toDouble();

  final s =
      semesterCredits ??
      (record.currentCredits > 0
          ? record.currentCredits
          : kDefaultSemesterCredits);
  final c = record.creditsCounted;
  final q = record.qualityPoints;
  double cgpaAfter(double g) => (q + g * s) / (c + s);

  return GpaForecast(
    predictedGpa: predicted,
    lowGpa: low,
    highGpa: high,
    std: std,
    trendPerSemester: slope,
    r2: r2,
    semestersUsed: n,
    semesterCredits: s,
    cgpaNow: record.cgpa,
    cgpaMid: cgpaAfter(predicted),
    cgpaLow: cgpaAfter(low),
    cgpaHigh: cgpaAfter(high),
    confidence: n < 3
        ? GpaConfidence.low
        : n < 5
        ? GpaConfidence.medium
        : GpaConfidence.good,
    creditsCounted: c,
    qualityPoints: q,
    forCurrentSemester: record.currentSemester != null,
    creditsAssumed: semesterCredits == null && record.currentCredits <= 0,
  );
}

// ---------------------------------------------------------------------------
// Evaluation
// ---------------------------------------------------------------------------

class GpaBacktest {
  const GpaBacktest({
    required this.samples,
    required this.modelMae,
    required this.baselineMae,
  });

  final int samples;

  /// Mean absolute error of the predicted semester GPA.
  final double modelMae;

  /// Baseline: "next semester equals the last one".
  final double baselineMae;

  bool get beatsBaseline => samples > 0 && modelMae < baselineMae;
}

/// Leave-the-future-out test: predict semester k from semesters 0..k-1 for
/// every k >= 3 and compare with the real GPA.
GpaBacktest backtestGpa(AcademicRecord record) {
  final trend = record.trend;
  var samples = 0;
  var modelErr = 0.0;
  var baseErr = 0.0;
  for (var k = 3; k < trend.length; k++) {
    final ys = [for (var i = 0; i < k; i++) trend[i].gpa];
    final xs = [for (var i = 0; i < k; i++) i.toDouble()];
    final fit = fitLine(xs, ys);
    if (fit == null) continue;
    final recent = ys.length > 3 ? ys.sublist(ys.length - 3) : ys;
    final recentMean = mean(recent);
    final w = fit.r2 * math.min(1.0, (k - 2) / 4);
    final pred = (w * fit.predict(k.toDouble()) + (1 - w) * recentMean)
        .clamp(0.0, 4.0)
        .toDouble();
    final actual = trend[k].gpa;
    modelErr += (pred - actual).abs();
    baseErr += (ys.last - actual).abs();
    samples++;
  }
  if (samples == 0) {
    return const GpaBacktest(samples: 0, modelMae: 0, baselineMae: 0);
  }
  return GpaBacktest(
    samples: samples,
    modelMae: modelErr / samples,
    baselineMae: baseErr / samples,
  );
}
