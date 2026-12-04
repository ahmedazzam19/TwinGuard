import 'dart:convert';

/// Academic record (Provisional Result page) and the CGPA engine.
///
/// Pure Dart (no Flutter, no storage) so it is easy to unit test.
///
/// How the CMS calculates CGPA, checked against a real transcript: a retaken
/// course REPLACES the earlier grade (the old attempt is dropped), only graded
/// courses count, and CGPA = total quality points / total credit hours.

/// Minimum CGPA to be awarded an undergraduate degree (per the Bahria academic
/// rules). Check the figure for your own programme.
const double kMinCgpaForDegree = 2.0;

/// Grade points exactly as they appear on the transcript. 'F' is not on the
/// transcript used to build this, so it is assumed to be 0.
const Map<String, double> kGradePoints = {
  'A': 4.0,
  'A-': 3.67,
  'B+': 3.33,
  'B': 3.0,
  'B-': 2.67,
  'C+': 2.33,
  'C': 2.0,
  'C-': 1.67,
  'D+': 1.33,
  'D': 1.0,
  'F': 0.0,
};

const List<String> kGradeOrder = [
  'A',
  'A-',
  'B+',
  'B',
  'B-',
  'C+',
  'C',
  'C-',
  'D+',
  'D',
  'F',
];

double? _toDouble(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim());
}

class CourseResult {
  const CourseResult({
    required this.semester,
    required this.code,
    required this.title,
    required this.credits,
    required this.grade,
    required this.points,
  });

  final String semester;
  final String code;
  final String title;
  final double credits;
  final String grade;

  /// Null while the course has no grade yet ('N/A' on the page).
  final double? points;

  bool get isGraded => points != null;
  double get qualityPoints => (points ?? 0) * credits;
}

class SemesterResult {
  const SemesterResult({
    required this.name,
    required this.courses,
    this.reportedGpa,
    this.reportedCgpa,
  });

  final String name;
  final List<CourseResult> courses;

  /// GPA and CGPA as printed by the CMS (null for the semester in progress).
  final double? reportedGpa;
  final double? reportedCgpa;

  /// True when no course in this semester has a grade yet.
  bool get isInProgress =>
      courses.isNotEmpty && courses.every((c) => !c.isGraded);

  double? get computedGpa {
    var credits = 0.0;
    var qp = 0.0;
    for (final c in courses) {
      if (!c.isGraded || c.credits <= 0) continue;
      credits += c.credits;
      qp += c.qualityPoints;
    }
    return credits == 0 ? null : qp / credits;
  }
}

class SemesterTrend {
  const SemesterTrend({required this.name, required this.gpa, this.cgpa});
  final String name;
  final double gpa;
  final double? cgpa;
}

class AcademicRecord {
  const AcademicRecord(this.semesters);

  final List<SemesterResult> semesters;

  /// Parses the JSON produced by the results-page extractor.
  factory AcademicRecord.fromJson(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final sems = <SemesterResult>[];
    for (final s in (j['semesters'] as List?) ?? const []) {
      final m = s as Map<String, dynamic>;
      final name = ((m['name'] as String?) ?? '').trim();
      final courses = <CourseResult>[];
      for (final c in (m['courses'] as List?) ?? const []) {
        final cm = c as Map<String, dynamic>;
        courses.add(
          CourseResult(
            semester: name,
            code: ((cm['code'] as String?) ?? '').trim(),
            title: ((cm['title'] as String?) ?? '').trim(),
            credits: _toDouble(cm['credits']) ?? 0,
            grade: ((cm['grade'] as String?) ?? '').trim(),
            points: _toDouble(cm['points']),
          ),
        );
      }
      sems.add(
        SemesterResult(
          name: name,
          courses: courses,
          reportedGpa: _toDouble(m['gpa']),
          reportedCgpa: _toDouble(m['cgpa']),
        ),
      );
    }
    return AcademicRecord(sems);
  }

  /// The grade that counts for each course code: the latest graded attempt.
  Map<String, CourseResult> get effectiveCourses {
    final map = <String, CourseResult>{};
    for (final s in semesters) {
      for (final c in s.courses) {
        if (c.isGraded)
          map[c.code] = c; // a later attempt replaces the earlier one
      }
    }
    return map;
  }

  double get creditsCounted =>
      effectiveCourses.values.fold<double>(0, (s, c) => s + c.credits);

  double get qualityPoints =>
      effectiveCourses.values.fold<double>(0, (s, c) => s + c.qualityPoints);

  double get cgpa => creditsCounted == 0 ? 0 : qualityPoints / creditsCounted;

  /// The last semester, if it has no grades yet.
  SemesterResult? get currentSemester {
    if (semesters.isEmpty) return null;
    final last = semesters.last;
    return last.isInProgress ? last : null;
  }

  /// Courses of the semester in progress that carry credit hours.
  List<CourseResult> get currentCourses =>
      currentSemester?.courses.where((c) => c.credits > 0).toList() ??
      const <CourseResult>[];

  double get currentCredits =>
      currentCourses.fold<double>(0, (s, c) => s + c.credits);

  List<SemesterTrend> get trend {
    final out = <SemesterTrend>[];
    for (final s in semesters) {
      final gpa = s.reportedGpa ?? s.computedGpa;
      if (gpa == null) continue;
      out.add(SemesterTrend(name: s.name, gpa: gpa, cgpa: s.reportedCgpa));
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// Target planner
// ---------------------------------------------------------------------------

enum GpaTargetStatus { alreadySecure, feasible, unreachable }

class GpaTarget {
  const GpaTarget({
    required this.target,
    required this.requiredGpa,
    required this.maxCgpa,
  });

  final double target;

  /// GPA needed in the coming semester to reach [target].
  final double requiredGpa;

  /// Best possible CGPA after the coming semester (all A grades).
  final double maxCgpa;

  GpaTargetStatus get status {
    if (requiredGpa <= 0) return GpaTargetStatus.alreadySecure;
    if (requiredGpa > 4.0 + 1e-9) return GpaTargetStatus.unreachable;
    return GpaTargetStatus.feasible;
  }
}

/// GPA you need over [semesterCredits] credit hours (default: the semester in
/// progress) to reach CGPA [target].
GpaTarget requiredGpaFor(
  AcademicRecord r,
  double target, {
  double? semesterCredits,
}) {
  final c = r.creditsCounted;
  final q = r.qualityPoints;
  final s = semesterCredits ?? r.currentCredits;
  if (s <= 0) {
    return GpaTarget(
      target: target,
      requiredGpa: r.cgpa >= target ? 0 : double.infinity,
      maxCgpa: r.cgpa,
    );
  }
  return GpaTarget(
    target: target,
    requiredGpa: (target * (c + s) - q) / s,
    maxCgpa: (q + 4.0 * s) / (c + s),
  );
}

// ---------------------------------------------------------------------------
// What-if projection
// ---------------------------------------------------------------------------

class PlannedCourse {
  const PlannedCourse(this.credits, this.points);
  final double credits;
  final double points;
}

class Projection {
  const Projection({required this.semesterGpa, required this.cgpa});
  final double semesterGpa;
  final double cgpa;
}

/// Projects the semester GPA and the CGPA for the grades in [plan].
/// [extraQualityPoints] adds the gain from retakes (see [retakeCandidates]).
Projection projectSemester(
  AcademicRecord r,
  List<PlannedCourse> plan, {
  double extraQualityPoints = 0,
}) {
  final credits = plan.fold<double>(0, (s, p) => s + p.credits);
  final qp = plan.fold<double>(0, (s, p) => s + p.credits * p.points);
  final totalCredits = r.creditsCounted + credits;
  return Projection(
    semesterGpa: credits == 0 ? 0 : qp / credits,
    cgpa: totalCredits == 0
        ? 0
        : (r.qualityPoints + extraQualityPoints + qp) / totalCredits,
  );
}

// ---------------------------------------------------------------------------
// Retake simulator
// ---------------------------------------------------------------------------

class RetakeCandidate {
  const RetakeCandidate({
    required this.course,
    required this.gainQualityPoints,
  });
  final CourseResult course;

  /// Quality points gained if the course is retaken and earns the assumed grade.
  final double gainQualityPoints;
}

/// Courses whose current grade is below [assumedPoints], biggest gain first.
/// Assumes the new grade REPLACES the old one (as on your transcript).
List<RetakeCandidate> retakeCandidates(
  AcademicRecord r, {
  required double assumedPoints,
}) {
  final out = <RetakeCandidate>[];
  for (final c in r.effectiveCourses.values) {
    final p = c.points;
    if (p == null || c.credits <= 0) continue;
    if (p < assumedPoints - 1e-9) {
      out.add(
        RetakeCandidate(
          course: c,
          gainQualityPoints: (assumedPoints - p) * c.credits,
        ),
      );
    }
  }
  out.sort((a, b) {
    final byGain = b.gainQualityPoints.compareTo(a.gainQualityPoints);
    return byGain != 0 ? byGain : a.course.code.compareTo(b.course.code);
  });
  return out;
}

/// CGPA after retaking all of [picks] (credit hours stay the same because the
/// new grade replaces the old one).
double cgpaAfterRetakes(AcademicRecord r, Iterable<RetakeCandidate> picks) {
  final c = r.creditsCounted;
  if (c == 0) return 0;
  final gain = picks.fold<double>(0, (s, p) => s + p.gainQualityPoints);
  return (r.qualityPoints + gain) / c;
}
