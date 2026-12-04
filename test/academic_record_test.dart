import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

// If your package name in pubspec.yaml is not `cms_twin`, change this import.
import 'package:cms_twin/academic_record.dart';

Map<String, dynamic> course(
  String code,
  String title,
  String credits,
  String grade,
  String points,
) => {
  'code': code,
  'title': title,
  'credits': credits,
  'grade': grade,
  'points': points,
};

/// S1: C1 = A, C2 = D.  S2: C2 retaken and earned B.  S3: in progress.
/// Counting the retake as a REPLACEMENT: 6 credits, 21 quality points, CGPA 3.5.
String recordJson({bool withCurrent = true}) => jsonEncode({
  'semesters': [
    {
      'name': 'S1',
      'gpa': '2.5',
      'cgpa': '2.5',
      'courses': [
        course('C1', 'Course 1', '3', 'A', '4'),
        course('C2', 'Course 2', '3', 'D', '1'),
      ],
    },
    {
      'name': 'S2',
      'gpa': '3.0',
      'cgpa': '3.5',
      'courses': [course('C2', 'Course 2', '3', 'B', '3')],
    },
    if (withCurrent)
      {
        'name': 'S3',
        'gpa': null,
        'cgpa': null,
        'courses': [
          course('C3', 'Course 3', '3', 'N/A', 'N/A'),
          course('C4', 'Internship', '0', 'N/A', 'N/A'),
        ],
      },
  ],
});

void main() {
  final r = AcademicRecord.fromJson(recordJson());

  group('parsing', () {
    test('reads semesters, courses and reported GPA', () {
      expect(r.semesters.length, 3);
      expect(r.semesters.first.courses.first.credits, 3.0);
      expect(r.semesters.first.reportedGpa, 2.5);
      expect(r.semesters[1].reportedCgpa, 3.5);
    });

    test('N/A means not graded yet', () {
      final c3 = r.semesters.last.courses.first;
      expect(c3.isGraded, false);
      expect(c3.points, isNull);
      expect(r.semesters.last.isInProgress, true);
      expect(r.semesters.first.isInProgress, false);
    });

    test('grade scale matches the transcript', () {
      expect(kGradePoints['B+'], 3.33);
      expect(kGradePoints['A-'], 3.67);
      expect(kGradePoints['D+'], 1.33);
    });
  });

  group('CGPA (a retake replaces the old grade)', () {
    test('effective courses use the latest graded attempt', () {
      expect(r.effectiveCourses.length, 2);
      expect(r.effectiveCourses['C2']!.points, 3.0);
    });

    test('credits, quality points and CGPA', () {
      expect(r.creditsCounted, 6.0);
      expect(r.qualityPoints, 21.0);
      expect(r.cgpa, closeTo(3.5, 1e-9));
    });

    test('semester GPA can be recomputed from the rows', () {
      expect(r.semesters.first.computedGpa, closeTo(2.5, 1e-9));
    });

    test('trend skips the semester without grades', () {
      final t = r.trend;
      expect(t.map((e) => e.name).toList(), ['S1', 'S2']);
      expect(t[1].gpa, 3.0);
      expect(t[1].cgpa, 3.5);
    });
  });

  group('current semester', () {
    test('zero-credit courses such as the internship are left out', () {
      expect(r.currentSemester?.name, 'S3');
      expect(r.currentCourses.length, 1);
      expect(r.currentCredits, 3.0);
    });

    test('no current semester when the last one has grades', () {
      final done = AcademicRecord.fromJson(recordJson(withCurrent: false));
      expect(done.currentSemester, isNull);
      expect(done.currentCredits, 0.0);
    });
  });

  group('target planner', () {
    test('required GPA this semester', () {
      // C = 6, Q = 21, semester = 3 credits.
      expect(requiredGpaFor(r, 3.6).requiredGpa, closeTo(3.8, 1e-9));
      expect(requiredGpaFor(r, 3.4).requiredGpa, closeTo(3.2, 1e-9));
      expect(requiredGpaFor(r, 3.0).requiredGpa, closeTo(2.0, 1e-9));
      expect(requiredGpaFor(r, 3.6).status, GpaTargetStatus.feasible);
    });

    test('best case and unreachable targets', () {
      final t = requiredGpaFor(r, 3.8);
      expect(t.requiredGpa, closeTo(4.4, 1e-9));
      expect(t.status, GpaTargetStatus.unreachable);
      expect(t.maxCgpa, closeTo(33 / 9, 1e-9));
    });

    test('already secured', () {
      expect(requiredGpaFor(r, 2.0).status, GpaTargetStatus.alreadySecure);
    });

    test('without a semester in progress', () {
      final done = AcademicRecord.fromJson(recordJson(withCurrent: false));
      expect(requiredGpaFor(done, 3.0).status, GpaTargetStatus.alreadySecure);
      expect(requiredGpaFor(done, 3.9).status, GpaTargetStatus.unreachable);
    });
  });

  group('what-if projection', () {
    test('semester GPA and CGPA for chosen grades', () {
      final p = projectSemester(r, const [PlannedCourse(3, 3.0)]);
      expect(p.semesterGpa, closeTo(3.0, 1e-9));
      expect(p.cgpa, closeTo(30 / 9, 1e-9)); // (21 + 9) / (6 + 3)
    });

    test('retake gain is added to the quality points', () {
      final p = projectSemester(r, const [
        PlannedCourse(3, 3.0),
      ], extraQualityPoints: 3);
      expect(p.cgpa, closeTo(33 / 9, 1e-9));
    });
  });

  group('retake simulator', () {
    test('only courses below the assumed grade are candidates', () {
      expect(retakeCandidates(r, assumedPoints: 3.0), isEmpty);
      final c = retakeCandidates(r, assumedPoints: 4.0);
      expect(c.length, 1);
      expect(c.single.course.code, 'C2');
      expect(c.single.gainQualityPoints, closeTo(3.0, 1e-9));
    });

    test('CGPA after retaking keeps credit hours the same', () {
      final c = retakeCandidates(r, assumedPoints: 4.0);
      expect(cgpaAfterRetakes(r, c), closeTo(4.0, 1e-9)); // (21 + 3) / 6
      expect(cgpaAfterRetakes(r, const []), closeTo(3.5, 1e-9));
    });
  });
}
