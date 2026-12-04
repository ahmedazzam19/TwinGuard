/// Attendance maths for one course.
///
/// Pure Dart (no Flutter imports) so it is easy to unit test. Everything uses
/// whole numbers on purpose: with doubles, a value like 24/30 hours (exactly
/// 80%) can come out as 79.99999 and flip a decision at the boundary.
///
/// All quantities are credit HOURS, exactly as the CMS reports them.
enum AttendanceRisk { safe, caution, critical, noData }

class AttendanceAdvice {
  const AttendanceAdvice({
    required this.attended,
    required this.held,
    required this.threshold,
  }) : assert(threshold > 0 && threshold < 100);

  /// Hours attended so far.
  final int attended;

  /// Hours held so far.
  final int held;

  /// Required attendance in whole percent, e.g. 80.
  final int threshold;

  bool get hasData => held > 0;

  /// Current attendance, 0 to 100 (0 when nothing has been held yet).
  double get percent => held == 0 ? 0 : attended * 100 / held;

  bool get isBelowThreshold => hasData && attended * 100 < threshold * held;

  /// Most hours you can still miss and stay at or above the threshold.
  /// Largest k with attended / (held + k) >= threshold / 100.
  int get canMiss {
    if (!hasData) return 0;
    final slack = attended * 100 - threshold * held;
    return slack < 0 ? 0 : slack ~/ threshold;
  }

  /// If below the threshold: the fewest hours you must attend IN A ROW
  /// (missing none) to get back to it. Smallest n with
  /// (attended + n) / (held + n) >= threshold / 100.
  int get mustAttend {
    if (!isBelowThreshold) return 0;
    final gap = threshold * held - attended * 100;
    final perHour = 100 - threshold;
    return (gap + perHour - 1) ~/ perHour; // ceiling division
  }

  AttendanceRisk get risk {
    if (!hasData) return AttendanceRisk.noData;
    if (isBelowThreshold) return AttendanceRisk.critical;
    if (canMiss <= 2) return AttendanceRisk.caution;
    return AttendanceRisk.safe;
  }

  /// Attendance percentage if you miss the next [hours] hours.
  double percentIfMissing(int hours) {
    final total = held + hours;
    return total <= 0 ? 0 : attended * 100 / total;
  }

  /// True if you would still be at or above the threshold after missing [hours].
  bool staysAboveIfMissing(int hours) =>
      attended * 100 >= threshold * (held + hours);
}
