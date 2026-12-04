import 'attendance_engine.dart';
import 'course_name.dart';

/// History engine for the Change Detector and Absence Insights features.
///
/// Pure Dart (no Flutter, no storage) so it is easy to unit test.
/// Everything is measured in credit HOURS, exactly as the CMS reports them.

// ---------------------------------------------------------------------------
// Tunable assumptions
// ---------------------------------------------------------------------------

/// This many hours added to a course between two checks is flagged as a
/// "bulk update" (probably late marking).
const int kBulkHoursThreshold = 8;

/// Weekday patterns need at least this many saved snapshots...
const int kMinSnapshotsForWeekday = 3;

/// ...and at least this many absent hours that could be placed on a weekday.
const double kMinAttributedHours = 3;

/// If two checks are further apart than this, the weekday of an absence is too
/// vague to estimate and it is left unattributed.
const int kMaxWindowDays = 14;

/// DateTime.weekday numbers: Monday = 1 ... Sunday = 7.
const Set<int> kDefaultClassDays = {1, 2, 3, 4, 5};

const List<String> kWeekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String _hrs(int n) => '$n hr${n == 1 ? '' : 's'}';

// ---------------------------------------------------------------------------
// Snapshot models
// ---------------------------------------------------------------------------

class CourseSnapshot {
  const CourseSnapshot({
    required this.name,
    this.teacher,
    required this.attended,
    required this.held,
  });

  final String name;
  final String? teacher;
  final int attended;
  final int held;

  /// Absent hours (never negative).
  int get absent => held > attended ? held - attended : 0;

  Map<String, dynamic> toJson() => {
    'name': name,
    'teacher': teacher,
    'attended': attended,
    'held': held,
  };

  factory CourseSnapshot.fromJson(Map<String, dynamic> j) => CourseSnapshot(
    name: j['name'] as String,
    teacher: j['teacher'] as String?,
    attended: (j['attended'] as num).toInt(),
    held: (j['held'] as num).toInt(),
  );
}

class AttendanceSnapshot {
  const AttendanceSnapshot({required this.takenAt, required this.courses});

  final DateTime takenAt;
  final List<CourseSnapshot> courses;

  /// True if every course has the same attended and held hours.
  bool sameCoursesAs(AttendanceSnapshot other) {
    if (courses.length != other.courses.length) return false;
    final mine = {for (final c in courses) c.name: c};
    for (final c in other.courses) {
      final m = mine[c.name];
      if (m == null || m.attended != c.attended || m.held != c.held) {
        return false;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
    'takenAt': takenAt.toIso8601String(),
    'courses': courses.map((c) => c.toJson()).toList(),
  };

  factory AttendanceSnapshot.fromJson(Map<String, dynamic> j) =>
      AttendanceSnapshot(
        takenAt: DateTime.parse(j['takenAt'] as String),
        courses: (j['courses'] as List)
            .map((c) => CourseSnapshot.fromJson(c as Map<String, dynamic>))
            .toList(),
      );
}

// ---------------------------------------------------------------------------
// Feature 3: Change and Error Detector
// ---------------------------------------------------------------------------

enum ChangeKind {
  newAbsence,
  present,
  absenceRemoved,
  attendedDropped,
  heldDropped,
  dataError,
  thresholdCrossed,
  thresholdRecovered,
  bulkUpdate,
  courseAdded,
  courseRemoved,
}

/// Higher index = more severe (used for sorting).
enum ChangeSeverity { info, good, warning, critical }

class AttendanceChange {
  const AttendanceChange({
    required this.kind,
    required this.severity,
    required this.course,
    required this.message,
    required this.detectedAt,
    required this.since,
    this.hours = 0,
  });

  final ChangeKind kind;
  final ChangeSeverity severity;
  final String course;
  final String message;

  /// When the newer snapshot was taken.
  final DateTime detectedAt;

  /// When the older snapshot was taken (the change happened in between).
  final DateTime since;
  final int hours;

  /// Routine updates (just "you were present") are hidden by default.
  bool get isRoutine => kind == ChangeKind.present;
}

/// Compares two snapshots and describes what changed per course.
List<AttendanceChange> diffSnapshots(
  AttendanceSnapshot prev,
  AttendanceSnapshot curr, {
  int threshold = 80,
}) {
  final out = <AttendanceChange>[];
  final before = {for (final c in prev.courses) c.name: c};
  final after = {for (final c in curr.courses) c.name: c};

  void add(
    ChangeKind kind,
    ChangeSeverity severity,
    String course,
    String message, {
    int hours = 0,
  }) {
    out.add(
      AttendanceChange(
        kind: kind,
        severity: severity,
        course: course,
        message: message,
        detectedAt: curr.takenAt,
        since: prev.takenAt,
        hours: hours,
      ),
    );
  }

  for (final c in curr.courses) {
    final p = before[c.name];
    if (p == null) {
      add(
        ChangeKind.courseAdded,
        ChangeSeverity.info,
        c.name,
        'New course appeared: ${c.name}.',
      );
      continue;
    }

    final dHeld = c.held - p.held;
    final dAtt = c.attended - p.attended;
    final dAbs = dHeld - dAtt; // change in absent hours

    final now = AttendanceAdvice(
      attended: c.attended,
      held: c.held,
      threshold: threshold,
    );
    final was = AttendanceAdvice(
      attended: p.attended,
      held: p.held,
      threshold: threshold,
    );
    final pct = now.percent.toStringAsFixed(1);

    // Impossible data: more attended than held.
    if (c.attended > c.held) {
      add(
        ChangeKind.dataError,
        ChangeSeverity.warning,
        c.name,
        '${c.name} now shows more attended hours than held hours '
        '(${c.attended}/${c.held}), which should not be possible. '
        'Report it to your teacher.',
      );
    }

    if (dAtt < 0 && dHeld < 0) {
      add(
        ChangeKind.attendedDropped,
        ChangeSeverity.warning,
        c.name,
        'Both attended (${p.attended} to ${c.attended}) and held '
        '(${p.held} to ${c.held}) hours in ${c.name} went down. This looks '
        'like a correction, so verify it with your teacher.',
      );
    } else if (dAtt < 0) {
      add(
        ChangeKind.attendedDropped,
        ChangeSeverity.warning,
        c.name,
        'Attended hours in ${c.name} dropped from ${p.attended} to '
        '${c.attended}. It may be a correction or a marking error, so check '
        'with your teacher.',
        hours: -dAtt,
      );
    } else if (dHeld < 0) {
      add(
        ChangeKind.heldDropped,
        ChangeSeverity.warning,
        c.name,
        'Held hours in ${c.name} dropped from ${p.held} to ${c.held}. A '
        'class may have been cancelled or corrected.',
        hours: -dHeld,
      );
    } else {
      if (dAbs > 0) {
        add(
          ChangeKind.newAbsence,
          ChangeSeverity.warning,
          c.name,
          '${_hrs(dAbs)} marked absent in ${c.name} (now $pct%).',
          hours: dAbs,
        );
      } else if (dAbs < 0) {
        add(
          ChangeKind.absenceRemoved,
          ChangeSeverity.good,
          c.name,
          '${_hrs(-dAbs)} of absence removed in ${c.name}. Attendance is '
          'now $pct%.',
          hours: -dAbs,
        );
      }
      if (dAtt > 0 && dAbs >= 0) {
        add(
          ChangeKind.present,
          ChangeSeverity.info,
          c.name,
          'Present for ${_hrs(dAtt)} in ${c.name}.',
          hours: dAtt,
        );
      }
      if (dHeld >= kBulkHoursThreshold) {
        add(
          ChangeKind.bulkUpdate,
          ChangeSeverity.info,
          c.name,
          '${_hrs(dHeld)} were added to ${c.name} at once, possibly late '
          'marking.',
          hours: dHeld,
        );
      }
    }

    if (was.hasData && now.hasData) {
      if (!was.isBelowThreshold && now.isBelowThreshold) {
        add(
          ChangeKind.thresholdCrossed,
          ChangeSeverity.critical,
          c.name,
          '${c.name} fell below $threshold% (now $pct%).',
        );
      } else if (was.isBelowThreshold && !now.isBelowThreshold) {
        add(
          ChangeKind.thresholdRecovered,
          ChangeSeverity.good,
          c.name,
          '${c.name} is back above $threshold% (now $pct%).',
        );
      }
    }
  }

  for (final p in prev.courses) {
    if (!after.containsKey(p.name)) {
      add(
        ChangeKind.courseRemoved,
        ChangeSeverity.info,
        p.name,
        '${p.name} is no longer listed.',
      );
    }
  }
  return out;
}

/// Every change across all saved snapshots, newest first.
List<AttendanceChange> buildChangeFeed(
  List<AttendanceSnapshot> snapshots, {
  int threshold = 80,
  int limit = 80,
}) {
  final sorted = [...snapshots]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  final all = <AttendanceChange>[];
  for (var i = 1; i < sorted.length; i++) {
    all.addAll(diffSnapshots(sorted[i - 1], sorted[i], threshold: threshold));
  }
  all.sort((a, b) {
    final byTime = b.detectedAt.compareTo(a.detectedAt);
    if (byTime != 0) return byTime;
    return b.severity.index.compareTo(a.severity.index);
  });
  return all.length > limit ? all.sublist(0, limit) : all;
}

// ---------------------------------------------------------------------------
// Feature 4: Absence Pattern Insights
// ---------------------------------------------------------------------------

class CourseAbsence {
  const CourseAbsence({
    required this.course,
    required this.absent,
    required this.held,
    required this.share,
  });

  final String course;
  final int absent;
  final int held;

  /// This course's share of all your absent hours, 0 to 1.
  final double share;

  double get ratePercent => held == 0 ? 0 : absent * 100 / held;
}

/// Where your absent hours come from. Needs only the latest snapshot.
List<CourseAbsence> absenceByCourse(AttendanceSnapshot latest) {
  final total = latest.courses.fold<int>(0, (s, c) => s + c.absent);
  final list = latest.courses
      .where((c) => c.held > 0)
      .map(
        (c) => CourseAbsence(
          course: c.name,
          absent: c.absent,
          held: c.held,
          share: total == 0 ? 0 : c.absent / total,
        ),
      )
      .toList();
  list.sort((a, b) => b.absent.compareTo(a.absent));
  return list;
}

enum PatternConfidence { low, medium, good }

class WeekdayPattern {
  const WeekdayPattern({
    required this.hoursByWeekday,
    required this.pinpointedHours,
    required this.spreadHours,
    required this.unattributedHours,
    required this.snapshotCount,
  });

  /// Estimated absent hours per weekday (1 = Monday ... 7 = Sunday).
  final Map<int, double> hoursByWeekday;

  /// Absent hours that fit exactly one possible class day.
  final double pinpointedHours;

  /// Absent hours that fit several possible class days (split evenly).
  final double spreadHours;

  /// Absent hours with no possible class day (e.g. only a weekend in between).
  final double unattributedHours;

  final int snapshotCount;

  double get attributedHours => pinpointedHours + spreadHours;

  double get pinpointShare =>
      attributedHours == 0 ? 0 : pinpointedHours / attributedHours;

  bool get hasEnoughData =>
      snapshotCount >= kMinSnapshotsForWeekday &&
      attributedHours >= kMinAttributedHours;

  PatternConfidence get confidence {
    if (pinpointShare >= 0.6) return PatternConfidence.good;
    if (pinpointShare >= 0.3) return PatternConfidence.medium;
    return PatternConfidence.low;
  }
}

/// Estimates on which weekdays your absences happen.
///
/// The CMS only reports totals, not dates, so an absence can only be placed
/// somewhere between two of your check-ins. Assumptions (classes run roughly
/// 8:30 to 17:00):
///  * if you checked in after [eveningHour], that day's classes are already in
///    the older snapshot, so the window starts the next day;
///  * if you checked in before [middayHour], that day's classes have not
///    happened yet, so the window ends the day before.
/// The absence is then split evenly over the class days in that window.
WeekdayPattern weekdayPattern(
  List<AttendanceSnapshot> snapshots, {
  Set<int> classDays = kDefaultClassDays,
  // Optional: weekdays on which each course meets (keys from
  // normalizeCourseName). With the timetable an absence can only fall on a
  // day the course actually meets, which makes the estimate much sharper.
  Map<String, Set<int>>? courseDays,
  int eveningHour = 17,
  int middayHour = 14,
}) {
  final sorted = [...snapshots]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  final byDay = <int, double>{for (var d = 1; d <= 7; d++) d: 0.0};
  var pinpointed = 0.0;
  var spread = 0.0;
  var unattributed = 0.0;

  for (var i = 1; i < sorted.length; i++) {
    final prev = sorted[i - 1];
    final curr = sorted[i];
    final windowDays = _candidateDays(
      prev.takenAt,
      curr.takenAt,
      courseDays == null ? classDays : const {1, 2, 3, 4, 5, 6, 7},
      eveningHour,
      middayHour,
    );
    final before = {for (final c in prev.courses) c.name: c};

    for (final c in curr.courses) {
      final p = before[c.name];
      if (p == null) continue;
      final dHeld = c.held - p.held;
      final dAtt = c.attended - p.attended;
      final dAbs = dHeld - dAtt;
      // Only ordinary new absences. Corrections and anomalies are skipped.
      if (dHeld < 0 || dAtt < 0 || dAbs <= 0) continue;

      // Days this course can have been missed on.
      final allowed = courseDays?[normalizeCourseName(c.name)] ?? classDays;
      final days = windowDays
          .where((d) => allowed.contains(d.weekday))
          .toList();

      if (days.isEmpty) {
        unattributed += dAbs;
        continue;
      }
      final share = dAbs / days.length;
      for (final d in days) {
        byDay[d.weekday] = byDay[d.weekday]! + share;
      }
      if (days.length == 1) {
        pinpointed += dAbs;
      } else {
        spread += dAbs;
      }
    }
  }

  return WeekdayPattern(
    hoursByWeekday: byDay,
    pinpointedHours: pinpointed,
    spreadHours: spread,
    unattributedHours: unattributed,
    snapshotCount: sorted.length,
  );
}

List<DateTime> _candidateDays(
  DateTime prev,
  DateTime curr,
  Set<int> classDays,
  int eveningHour,
  int middayHour,
) {
  // UTC dates so daylight-saving changes cannot shift the day arithmetic.
  DateTime utcDay(DateTime t) => DateTime.utc(t.year, t.month, t.day);

  var start = utcDay(prev);
  if (prev.hour >= eveningHour) start = start.add(const Duration(days: 1));
  var end = utcDay(curr);
  if (curr.hour < middayHour) end = end.subtract(const Duration(days: 1));

  if (end.isBefore(start)) return const [];
  if (end.difference(start).inDays + 1 > kMaxWindowDays) return const [];

  final days = <DateTime>[];
  for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1))) {
    if (classDays.contains(d.weekday)) days.add(d);
  }
  return days;
}

/// Short, plain-language findings for the Patterns tab.
List<String> buildInsights({
  required AttendanceSnapshot latest,
  required WeekdayPattern pattern,
}) {
  final byCourse = absenceByCourse(latest);
  if (byCourse.isEmpty) {
    return ['No attendance hours have been held yet.'];
  }
  final out = <String>[];
  final totalAbsent = byCourse.fold<int>(0, (s, c) => s + c.absent);

  if (totalAbsent == 0) {
    out.add('No absences recorded so far. Keep it up!');
  } else {
    final top = byCourse.first;
    if (totalAbsent >= 4 && top.share >= 0.5) {
      out.add(
        '${top.course} accounts for ${top.absent} of your '
        '$totalAbsent absent hours (${(top.share * 100).round()}%).',
      );
    } else {
      final n = byCourse.where((c) => c.absent > 0).length;
      out.add(
        'You have $totalAbsent absent hours in total, spread across '
        '$n course${n == 1 ? '' : 's'}.',
      );
    }
  }

  if (pattern.hasEnoughData) {
    final top = pattern.hoursByWeekday.entries.reduce(
      (a, b) => a.value >= b.value ? a : b,
    );
    final share = top.value / pattern.attributedHours;
    if (share >= 0.4) {
      out.add(
        'About ${(share * 100).round()}% of your absences fall on '
        '${kWeekdayNames[top.key - 1]}s.',
      );
    } else {
      out.add(
        'No strong weekday pattern: your absences are spread across '
        'the week.',
      );
    }
  } else {
    out.add(
      'Weekday patterns appear after a few days of check-ins '
      '(${pattern.snapshotCount} saved so far).',
    );
  }
  return out;
}
