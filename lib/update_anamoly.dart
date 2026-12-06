import 'dart:math' as math;

import 'attendance_history.dart';
import 'ml_math.dart';

/// Feature 3: statistical anomaly detection on CMS attendance updates.
///
/// Your existing change detector flags a "bulk update" with ONE fixed number
/// (kBulkHoursThreshold = 8). That is the same for every course and teacher.
/// This module LEARNS what is normal for each course from its own history and
/// flags what is unusual:
///
///  1. Late-marking bursts. Each update adds `dHeld` hours after a gap of
///     `gap` days. The course's normal pace is the median hours-per-day over
///     its updates, so the expected addition is `pace * gap`. The residual
///     `dHeld - expected` is scored with a robust z-score (median / MAD), which
///     a single outlier cannot distort. A big residual after a SHORT gap is a
///     teacher who marked many classes at once; a big addition after a LONG
///     gap is normal and is not flagged.
///  2. Absence spikes. Using the course's absence rate BEFORE the update, a
///     binomial tail test asks "how likely were this many new absences by
///     chance?". Very unlikely ones are flagged: either a real bad patch or a
///     marking mistake worth checking.
///
/// Pure Dart (no Flutter, no storage).

const double kRobustZThreshold = 3.5;

/// A course needs at least this many updates before it is judged.
const int kMinUpdatesForAnomaly = 4;

/// Ignore bursts smaller than this many hours (credit-hour granularity).
const int kMinBurstHours = 3;

/// Smallest spread (hours) used when a course's updates are almost constant.
const double kMinScaleHours = 1.0;

/// Spike test: flag when the chance of this many absences is below this.
const double kSpikeSignificance = 0.01;

const int kMinAbsencesForSpike = 3;

/// The absence-rate estimate needs this many held hours before the update.
const int kMinHeldForSpike = 6;

enum AnomalyKind { lateMarkingBurst, absenceSpike }

class UpdateAnomaly {
  const UpdateAnomaly({
    required this.kind,
    required this.course,
    required this.teacher,
    required this.detectedAt,
    required this.since,
    required this.hoursAdded,
    required this.absencesAdded,
    required this.score,
    required this.message,
  });

  final AnomalyKind kind;
  final String course;
  final String? teacher;
  final DateTime detectedAt;
  final DateTime since;
  final int hoursAdded;
  final int absencesAdded;

  /// Burst: robust z-score. Spike: -log10 of the probability by chance.
  /// Higher = more unusual.
  final double score;
  final String message;
}

class TeacherMarkingProfile {
  const TeacherMarkingProfile({
    required this.teacher,
    required this.updates,
    required this.burstCount,
    required this.avgHoursPerUpdate,
  });

  final String teacher;
  final int updates;
  final int burstCount;
  final double avgHoursPerUpdate;

  /// Share of this teacher's updates that were late-marking bursts, 0..1.
  double get burstShare => updates == 0 ? 0 : burstCount / updates;
}

class AnomalyReport {
  const AnomalyReport({required this.anomalies, required this.teachers});

  /// Newest first.
  final List<UpdateAnomaly> anomalies;

  /// Teachers with enough updates, worst marking behaviour first.
  final List<TeacherMarkingProfile> teachers;

  bool get isEmpty => anomalies.isEmpty;
}

class _Event {
  const _Event({
    required this.course,
    required this.teacher,
    required this.at,
    required this.since,
    required this.dHeld,
    required this.dAbsent,
    required this.prevHeld,
    required this.prevAbsent,
  });

  final String course;
  final String? teacher;
  final DateTime at;
  final DateTime since;
  final int dHeld;
  final int dAbsent;
  final int prevHeld;
  final int prevAbsent;

  double get gapDays {
    final d = at.difference(since).inMinutes / 1440.0;
    return d < 1 ? 1 : d; // floor at one day
  }
}

List<_Event> _events(List<AttendanceSnapshot> history, String course) {
  final pts = <MapEntry<DateTime, CourseSnapshot>>[];
  for (final s in history) {
    for (final c in s.courses) {
      if (c.name == course) {
        pts.add(MapEntry(s.takenAt, c));
        break;
      }
    }
  }
  pts.sort((a, b) => a.key.compareTo(b.key));
  final out = <_Event>[];
  for (var i = 1; i < pts.length; i++) {
    final p = pts[i - 1].value;
    final c = pts[i].value;
    final dHeld = c.held - p.held;
    if (dHeld <= 0) continue;
    var dAbs = c.absent - p.absent;
    if (dAbs < 0) dAbs = 0;
    if (dAbs > dHeld) dAbs = dHeld;
    out.add(
      _Event(
        course: course,
        teacher: c.teacher ?? p.teacher,
        at: pts[i].key,
        since: pts[i - 1].key,
        dHeld: dHeld,
        dAbsent: dAbs,
        prevHeld: p.held,
        prevAbsent: p.absent,
      ),
    );
  }
  return out;
}

String _hrs(int n) => '$n hr${n == 1 ? '' : 's'}';

AnomalyReport detectUpdateAnomalies(
  List<AttendanceSnapshot> history, {
  double zThreshold = kRobustZThreshold,
  int minUpdates = kMinUpdatesForAnomaly,
}) {
  final names = <String>{};
  for (final s in history) {
    for (final c in s.courses) {
      names.add(c.name);
    }
  }

  final anomalies = <UpdateAnomaly>[];
  final teacherUpdates = <String, int>{};
  final teacherBursts = <String, int>{};
  final teacherHours = <String, int>{};

  for (final name in names) {
    final ev = _events(history, name);
    if (ev.isEmpty) continue;

    // Teacher bookkeeping (counts every update, flagged or not).
    final teacher = ev.last.teacher;
    if (teacher != null && teacher.trim().isNotEmpty) {
      teacherUpdates[teacher] = (teacherUpdates[teacher] ?? 0) + ev.length;
      teacherHours[teacher] =
          (teacherHours[teacher] ?? 0) + ev.fold<int>(0, (s, e) => s + e.dHeld);
    }
    if (ev.length < minUpdates) continue;

    // --- 1. Late-marking bursts -------------------------------------------
    final pace = median([for (final e in ev) e.dHeld / e.gapDays]);
    final residuals = [for (final e in ev) e.dHeld - pace * e.gapDays];
    final centre = median(residuals);
    final scale = math.max(1.4826 * mad(residuals), kMinScaleHours);
    for (var i = 0; i < ev.length; i++) {
      final e = ev[i];
      final z = (residuals[i] - centre) / scale;
      if (z >= zThreshold && e.dHeld >= kMinBurstHours) {
        if (teacher != null) {
          teacherBursts[teacher] = (teacherBursts[teacher] ?? 0) + 1;
        }
        anomalies.add(
          UpdateAnomaly(
            kind: AnomalyKind.lateMarkingBurst,
            course: name,
            teacher: e.teacher,
            detectedAt: e.at,
            since: e.since,
            hoursAdded: e.dHeld,
            absencesAdded: e.dAbsent,
            score: z,
            message:
                '$name: ${_hrs(e.dHeld)} appeared at once, far more than the '
                'usual pace for this course. The teacher probably marked '
                'late, so check the new entries.',
          ),
        );
      }
    }

    // --- 2. Absence spikes ------------------------------------------------
    for (final e in ev) {
      if (e.prevHeld < kMinHeldForSpike) continue;
      if (e.dAbsent < kMinAbsencesForSpike) continue;
      final p = (e.prevAbsent + 1) / (e.prevHeld + 2); // smoothed past rate
      final tail = binomialUpperTail(e.dHeld, p, e.dAbsent);
      if (tail < kSpikeSignificance) {
        anomalies.add(
          UpdateAnomaly(
            kind: AnomalyKind.absenceSpike,
            course: name,
            teacher: e.teacher,
            detectedAt: e.at,
            since: e.since,
            hoursAdded: e.dHeld,
            absencesAdded: e.dAbsent,
            score: tail <= 0 ? 10 : -math.log(tail) / math.ln10,
            message:
                '$name: ${_hrs(e.dAbsent)} absent out of ${_hrs(e.dHeld)} '
                'newly marked. With your usual record this is very unlikely '
                '(about ${(tail * 100).toStringAsFixed(2)}%). It may be a '
                'real bad patch or a marking mistake, so check it.',
          ),
        );
      }
    }
  }

  anomalies.sort((a, b) => b.detectedAt.compareTo(a.detectedAt));

  final teachers = <TeacherMarkingProfile>[];
  teacherUpdates.forEach((t, n) {
    if (n < minUpdates) return;
    teachers.add(
      TeacherMarkingProfile(
        teacher: t,
        updates: n,
        burstCount: teacherBursts[t] ?? 0,
        avgHoursPerUpdate: (teacherHours[t] ?? 0) / n,
      ),
    );
  });
  teachers.sort((a, b) => b.burstShare.compareTo(a.burstShare));

  return AnomalyReport(anomalies: anomalies, teachers: teachers);
}
