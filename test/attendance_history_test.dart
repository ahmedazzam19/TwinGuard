import 'package:flutter_test/flutter_test.dart';

// If your package name in pubspec.yaml is not `cms_twin`, change this import.
import 'package:cms_twin/attendance_history.dart';

/// Builds a snapshot: data maps course name -> [attended, held].
AttendanceSnapshot snap(DateTime t, Map<String, List<int>> data) =>
    AttendanceSnapshot(
      takenAt: t,
      courses: [
        for (final e in data.entries)
          CourseSnapshot(name: e.key, attended: e.value[0], held: e.value[1]),
      ],
    );

List<ChangeKind> kindsOf(List<AttendanceChange> changes) =>
    changes.map((c) => c.kind).toList();

// Dates used below (2026): Mon 30 Nov, Tue 1 Dec, Wed 2 Dec, Thu 3 Dec,
// Fri 4 Dec, Sat 5 Dec, Sun 6 Dec, Mon 7 Dec, Tue 8 Dec.
final tueEve = DateTime(2026, 12, 1, 18);
final wedEve = DateTime(2026, 12, 2, 18);
final thuEve = DateTime(2026, 12, 3, 18);
final friEve = DateTime(2026, 12, 4, 18);

void main() {
  group('diffSnapshots (Change and Error Detector)', () {
    test('no change gives no events', () {
      final a = snap(tueEve, {
        'A': [30, 36],
      });
      final b = snap(wedEve, {
        'A': [30, 36],
      });
      expect(diffSnapshots(a, b), isEmpty);
    });

    test('new absence, and it pushes the course under 80%', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [30, 39],
        }),
        threshold: 80,
      );
      final kinds = kindsOf(changes);
      expect(kinds, contains(ChangeKind.newAbsence));
      expect(kinds, contains(ChangeKind.thresholdCrossed));
      expect(kinds, isNot(contains(ChangeKind.present)));
      expect(
        changes.firstWhere((c) => c.kind == ChangeKind.newAbsence).hours,
        3,
      );
    });

    test('present only is a routine update', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [32, 38],
        }),
      );
      expect(kindsOf(changes), [ChangeKind.present]);
      expect(changes.single.hours, 2);
      expect(changes.single.isRoutine, true);
    });

    test('attended hours dropping is flagged as a possible error', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [28, 36],
        }),
      );
      final kinds = kindsOf(changes);
      expect(kinds, contains(ChangeKind.attendedDropped));
      expect(kinds, isNot(contains(ChangeKind.newAbsence)));
      expect(
        changes
            .firstWhere((c) => c.kind == ChangeKind.attendedDropped)
            .severity,
        ChangeSeverity.warning,
      );
    });

    test('held hours dropping is flagged', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [30, 34],
        }),
      );
      expect(kindsOf(changes), [ChangeKind.heldDropped]);
    });

    test('an absence being removed is good news', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [31, 36],
        }),
      );
      final removed = changes.firstWhere(
        (c) => c.kind == ChangeKind.absenceRemoved,
      );
      expect(removed.hours, 1);
      expect(removed.severity, ChangeSeverity.good);
      expect(kindsOf(changes), isNot(contains(ChangeKind.present)));
    });

    test('more attended than held is reported as a data error', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [36, 36],
        }),
        snap(wedEve, {
          'A': [37, 36],
        }),
      );
      expect(kindsOf(changes), contains(ChangeKind.dataError));
    });

    test('crossing back above the threshold is reported', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [30, 40],
        }), // 75%
        snap(wedEve, {
          'A': [34, 41],
        }), // 82.9%
        threshold: 80,
      );
      expect(kindsOf(changes), contains(ChangeKind.thresholdRecovered));
    });

    test('a large jump in held hours is flagged as a bulk update', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [10, 12],
        }),
        snap(wedEve, {
          'A': [20, 22],
        }),
      );
      expect(kindsOf(changes), contains(ChangeKind.bulkUpdate));
    });

    test('courses appearing and disappearing', () {
      final changes = diffSnapshots(
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'B': [10, 12],
        }),
      );
      final kinds = kindsOf(changes);
      expect(kinds, contains(ChangeKind.courseAdded));
      expect(kinds, contains(ChangeKind.courseRemoved));
    });
  });

  group('buildChangeFeed', () {
    test('newest first, most severe first within the same check', () {
      final feed = buildChangeFeed([
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [30, 37],
        }), // 81.1%: still above 80
        snap(thuEve, {
          'A': [30, 38],
        }), // 78.9%: crosses below 80
      ], threshold: 80);

      expect(feed.first.detectedAt, thuEve);
      expect(feed.first.kind, ChangeKind.thresholdCrossed); // critical first
      expect(feed.last.detectedAt, wedEve);
    });
  });

  group('snapshots', () {
    test('sameCoursesAs ignores order and compares hours', () {
      final a = snap(tueEve, {
        'A': [30, 36],
        'B': [10, 12],
      });
      final b = snap(wedEve, {
        'B': [10, 12],
        'A': [30, 36],
      });
      final c = snap(wedEve, {
        'B': [10, 12],
        'A': [30, 37],
      });
      expect(a.sameCoursesAs(b), true);
      expect(a.sameCoursesAs(c), false);
    });

    test('JSON round trip', () {
      final a = snap(tueEve, {
        'A': [30, 36],
      });
      final back = AttendanceSnapshot.fromJson(a.toJson());
      expect(back.takenAt, a.takenAt);
      expect(back.courses.single.name, 'A');
      expect(back.courses.single.attended, 30);
      expect(back.courses.single.held, 36);
    });
  });

  group('weekdayPattern (Absence Pattern Insights)', () {
    test('evening check-ins pin an absence to a single day', () {
      // Tue evening -> Wed evening: only Wednesday can contain it.
      final p = weekdayPattern([
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [30, 38],
        }),
      ]);
      expect(p.hoursByWeekday[DateTime.wednesday], 2.0);
      expect(p.pinpointedHours, 2.0);
      expect(p.spreadHours, 0.0);
    });

    test('morning check-ins attribute the absence to the previous day', () {
      final p = weekdayPattern([
        snap(DateTime(2026, 11, 30, 8, 36), {
          'A': [30, 36],
        }), // Mon morning
        snap(DateTime(2026, 12, 1, 8, 36), {
          'A': [30, 38],
        }), // Tue morning
      ]);
      expect(p.hoursByWeekday[DateTime.monday], 2.0);
      expect(p.pinpointedHours, 2.0);
    });

    test('a long gap spreads the absence over the class days in it', () {
      // Fri evening -> Tue evening: Sat and Sun are not class days.
      final p = weekdayPattern([
        snap(friEve, {
          'A': [30, 36],
        }),
        snap(DateTime(2026, 12, 8, 18), {
          'A': [30, 38],
        }),
      ]);
      expect(p.hoursByWeekday[DateTime.monday], 1.0);
      expect(p.hoursByWeekday[DateTime.tuesday], 1.0);
      expect(p.spreadHours, 2.0);
      expect(p.pinpointedHours, 0.0);
    });

    test('a weekend-only gap leaves the absence unattributed', () {
      final p = weekdayPattern([
        snap(friEve, {
          'A': [30, 36],
        }),
        snap(DateTime(2026, 12, 6, 18), {
          'A': [30, 38],
        }), // Sunday evening
      ]);
      expect(p.unattributedHours, 2.0);
      expect(p.attributedHours, 0.0);
    });

    test('a gap longer than two weeks is too vague to use', () {
      final p = weekdayPattern([
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(DateTime(2026, 12, 30, 18), {
          'A': [30, 38],
        }),
      ]);
      expect(p.unattributedHours, 2.0);
    });

    test('corrections and anomalies are not counted as absences', () {
      final p = weekdayPattern([
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [28, 36],
        }), // attended dropped
      ]);
      expect(p.attributedHours, 0.0);
      expect(p.unattributedHours, 0.0);
    });

    test('needs enough snapshots and hours before showing a pattern', () {
      final two = weekdayPattern([
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [30, 39],
        }),
      ]);
      expect(two.hasEnoughData, false); // only 2 snapshots

      final three = weekdayPattern([
        snap(tueEve, {
          'A': [30, 36],
        }),
        snap(wedEve, {
          'A': [30, 38],
        }), // 2 hrs on Wednesday
        snap(thuEve, {
          'A': [30, 39],
        }), // 1 hr on Thursday
      ]);
      expect(three.hasEnoughData, true);
      expect(three.confidence, PatternConfidence.good);
    });
  });

  group('absenceByCourse and insights (real numbers)', () {
    final latest = snap(wedEve, {
      'Virtual Systems and Services': [30, 36],
      'Virtual Systems and Services Lab': [36, 36],
      'Islamic Studies': [22, 24],
      'Business Intelligence and Analytic': [31, 36],
      'Information Systems Auditing and Assurance': [32, 35],
      'Project II': [0, 0],
    });

    test('ranks courses by absent hours and skips courses with none held', () {
      final list = absenceByCourse(latest);
      expect(list.length, 5); // Project II (0/0) is excluded
      expect(list.first.course, 'Virtual Systems and Services');
      expect(list.first.absent, 6);
      expect(list.first.share, closeTo(6 / 16, 1e-9));
      expect(list.last.absent, 0);
    });

    test('insight text with little history', () {
      final insights = buildInsights(
        latest: latest,
        pattern: weekdayPattern([latest]),
      );
      expect(insights.first, contains('16 absent hours'));
      expect(insights.first, contains('spread across 4 courses'));
      expect(insights.last, contains('Weekday patterns appear'));
    });

    test('one dominant course is called out', () {
      final dominant = snap(wedEve, {
        'A': [10, 20],
        'B': [18, 20],
      });
      final insights = buildInsights(
        latest: dominant,
        pattern: weekdayPattern([dominant]),
      );
      expect(insights.first, contains('A accounts for 10 of your 12'));
    });
  });
}
