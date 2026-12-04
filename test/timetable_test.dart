import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

// If your package name in pubspec.yaml is not `cms_twin`, change these imports.
import 'package:cms_twin/attendance_history.dart';
import 'package:cms_twin/timetable.dart';

// Minutes after midnight.
const m830 = 510;
const m1000 = 600;
const m1130 = 690;
const m1300 = 780;
const m1430 = 870;

/// Builds a 96-slot (15 minutes each) string like the CMS does.
String slots(int startMin, int endMin) =>
    '0' * (startMin ~/ 15) +
    '1' * ((endMin - startMin) ~/ 15) +
    '0' * (96 - endMin ~/ 15);

Map<String, dynamic> ev(
  int day,
  int start,
  int end,
  String course,
  String building,
) => {
  'weekDay': day,
  'timeSlot': slots(start, end),
  'timing': '',
  'data': {
    'courseTitle': course,
    'facultyMemberName': 'Teacher',
    'roomName': 'R1',
    'buildingAlias': building,
  },
};

Timetable build(List<Map<String, dynamic>> events) =>
    Timetable.fromCalendarJson(
      jsonEncode({
        'semester': 'Fall-2026',
        'timeSlots': '0' * 96,
        'eventsData': events,
      }),
    );

/// Same shape as a real semester: back-to-back classes on two campuses.
Timetable sample() => build([
  ev(4, m830, m1130, 'Lab', 'OLD CAMPUS'),
  ev(4, m1130, m1300, 'Course B', 'NEW CAMPUS'),
  ev(1, m1300, m1430, 'Course C', 'OLD CAMPUS'),
  ev(1, m1000, m1130, 'Course A', 'OLD CAMPUS'),
  ev(1, m1130, m1300, 'Course B', 'NEW CAMPUS'),
  ev(2, m1000, m1130, 'Course A', 'OLD CAMPUS'),
  ev(2, m1300, m1430, 'Course C', 'OLD CAMPUS'),
]);

void main() {
  group('parsing', () {
    test('reads days, times and durations, sorted by day then time', () {
      final t = sample();
      expect(t.semester, 'Fall-2026');
      expect(t.entries.length, 7);
      final first = t.entries.first;
      expect(first.weekday, 1);
      expect(first.course, 'Course A');
      expect(first.startMinute, m1000);
      expect(first.endMinute, m1130);
      expect(first.durationMinutes, 90);
      expect(first.durationHours, 1.5);
      expect(t.entries.last.weekday, 4);
    });

    test('falls back to the timing text when there is no slot string', () {
      final t = Timetable.fromCalendarJson(
        jsonEncode({
          'semester': 'X',
          'eventsData': [
            {
              'weekDay': 1,
              'timeSlot': '',
              'timing': '10:00 AM - 11:30 AM',
              'data': {'courseTitle': 'A'},
            },
            {
              'weekDay': 2,
              'timeSlot': '',
              'timing': '1:00 PM - 2:30 PM',
              'data': {'courseTitle': 'B'},
            },
          ],
        }),
      );
      expect(t.entries[0].startMinute, m1000);
      expect(t.entries[0].endMinute, m1130);
      expect(t.entries[1].startMinute, m1300);
      expect(t.entries[1].endMinute, m1430);
    });

    test('formatMinute', () {
      expect(formatMinute(m830), '8:30 AM');
      expect(formatMinute(m1300), '1:00 PM');
      expect(formatMinute(0), '12:00 AM');
      expect(formatMinute(720), '12:00 PM');
    });
  });

  group('weekly load', () {
    test('12 hours a week in the sample', () {
      expect(sample().totalHoursPerWeek, 12.0);
    });

    test('hours per day and per course', () {
      final t = sample();
      expect(t.hoursOnDay(1), 4.5);
      expect(t.hoursOnDay(2), 3.0);
      expect(t.hoursOnDay(3), 0.0);
      expect(t.hoursOnDay(4), 4.5);
      final a = t.weeklyLoad().firstWhere((c) => c.course == 'Course A');
      expect(a.hoursPerWeek, 3.0);
      expect(a.weekdays, [1, 2]);
    });

    test('courseDays uses normalised names', () {
      final days = sample().courseDays();
      expect(days['course a'], {1, 2});
      expect(days['lab'], {4});
    });
  });

  group('campus changes and free time', () {
    test('finds back-to-back classes in different buildings', () {
      final hops = sample().campusHops();
      expect(hops.length, 3); // Mon A to B, Mon B to C, Thu Lab to B
      expect(hops.every((h) => h.gapMinutes == 0), true);
    });

    test('a gap longer than the limit is not a hop', () {
      final t = build([
        ev(1, m1000, m1130, 'A', 'OLD CAMPUS'),
        ev(1, m1130 + 45, m1300 + 45, 'B', 'NEW CAMPUS'),
      ]);
      expect(t.campusHops(), isEmpty);
      expect(t.campusHops(maxGapMinutes: 60).length, 1);
    });

    test('free slots between classes', () {
      final free = sample().freeSlots(2); // Tue: 10:00-11:30 and 13:00-14:30
      expect(free.length, 3);
      expect(free[0].startMinute, m830);
      expect(free[0].endMinute, m1000);
      expect(free[1].minutes, 90);
      expect(free[2].endMinute, 1020);
    });
  });

  group('now', () {
    final t = sample();

    test('in class and next class on Monday 10:30', () {
      final s = t.todayStatus(DateTime(2026, 12, 7, 10, 30)); // a Monday
      expect(s.current?.course, 'Course A');
      expect(s.next?.course, 'Course B');
    });

    test('nothing left on Monday evening, next is Tuesday', () {
      final now = DateTime(2026, 12, 7, 15, 0);
      final s = t.todayStatus(now);
      expect(s.current, isNull);
      expect(s.next, isNull);
      final up = t.nextClassAfter(now)!;
      expect(up.entry.weekday, 2);
      expect(up.daysAhead, 1);
    });

    test('a day without classes looks ahead', () {
      final up = t.nextClassAfter(DateTime(2026, 12, 2, 9, 0))!; // a Wednesday
      expect(up.entry.course, 'Lab');
      expect(up.daysAhead, 1);
    });
  });

  group('skip impact', () {
    final lecture = sample().entries.first; // 90 minutes

    test('exactly at the limit after skipping is still allowed', () {
      final i = skipImpact(lecture, const CourseHours(30, 36), 80);
      expect(i.hasData, true);
      expect(i.percentBefore, closeTo(83.33, 0.01));
      expect(i.percentAfter, closeTo(80.0, 0.001)); // 30 / 37.5
      expect(i.staysAboveLimit, true);
      expect(i.canMissHoursAfter, 0.0);
    });

    test('plenty of room left', () {
      final i = skipImpact(lecture, const CourseHours(22, 24), 80);
      expect(i.percentAfter, closeTo(86.27, 0.01)); // 22 / 25.5
      expect(i.canMissHoursAfter, 2.0);
    });

    test('a 3-hour lab pushes a tight course under the limit', () {
      final lab = sample().forDay(4).first; // Thursday 8:30 to 11:30
      expect(lab.course, 'Lab');
      expect(lab.durationMinutes, 180);
      final i = skipImpact(lab, const CourseHours(30, 36), 80);
      expect(i.staysAboveLimit, false);
    });

    test('no data when the course has no attendance yet', () {
      expect(skipImpact(lecture, null, 80).hasData, false);
      expect(skipImpact(lecture, const CourseHours(0, 0), 80).hasData, false);
    });

    test('rankSkips puts safe, cheap skips first and unsafe ones last', () {
      final t = sample();
      final ranked = rankSkips(t, {
        'course a': const CourseHours(22, 24), // safe
        'lab': const CourseHours(30, 36), // skipping the lab breaks 80%
      }, 80);
      expect(ranked.first.entry.course, 'Course A');
      expect(ranked.first.staysAboveLimit, true);
      expect(ranked.last.entry.course, 'Lab');
      expect(ranked.last.staysAboveLimit, false);
    });
  });

  group('exact weekdays from the timetable', () {
    AttendanceSnapshot snap(DateTime at, int attended, int held) =>
        AttendanceSnapshot(
          takenAt: at,
          courses: [CourseSnapshot(name: 'A', attended: attended, held: held)],
        );

    test('without a timetable an absence is spread over class days', () {
      final p = weekdayPattern([
        snap(DateTime(2026, 12, 4, 18), 30, 36), // Fri evening
        snap(DateTime(2026, 12, 8, 18), 30, 38), // Tue evening
      ]);
      expect(p.hoursByWeekday[1], 1.0);
      expect(p.hoursByWeekday[2], 1.0);
      expect(p.pinpointedHours, 0.0);
    });

    test('with a timetable it lands on the day the course meets', () {
      final p = weekdayPattern(
        [
          snap(DateTime(2026, 12, 4, 18), 30, 36),
          snap(DateTime(2026, 12, 8, 18), 30, 38),
        ],
        courseDays: {
          'a': {1}, // course A only meets on Mondays
        },
      );
      expect(p.hoursByWeekday[1], 2.0);
      expect(p.hoursByWeekday[2], 0.0);
      expect(p.pinpointedHours, 2.0);
    });
  });
}
