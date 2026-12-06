import 'package:flutter_test/flutter_test.dart';
import 'package:cms_twin/attendance_history.dart';
import 'package:cms_twin/update_anamoly.dart';

final day0 = DateTime(2026, 12, 1, 18);

/// One snapshot per entry; [day] is the offset in days from 1 Dec 18:00.
/// Each row is [day, attended, held].
List<AttendanceSnapshot> series(
  List<List<int>> rows, {
  String name = 'DS',
  String teacher = 'Dr X',
}) => [
  for (final r in rows)
    AttendanceSnapshot(
      takenAt: day0.add(Duration(days: r[0])),
      courses: [
        CourseSnapshot(
          name: name,
          teacher: teacher,
          attended: r[1],
          held: r[2],
        ),
      ],
    ),
];

void main() {
  group('late-marking bursts', () {
    test('flags 9 hours appearing at once after a one-day gap', () {
      final h = series([
        [0, 3, 3],
        [1, 4, 4],
        [2, 5, 5],
        [3, 6, 6],
        [4, 7, 7],
        [5, 8, 8],
        [6, 9, 9],
        [7, 18, 18], // +9 hours in one day
      ]);
      final r = detectUpdateAnomalies(h);
      final bursts = r.anomalies
          .where((a) => a.kind == AnomalyKind.lateMarkingBurst)
          .toList();
      expect(bursts, hasLength(1));
      expect(bursts.first.hoursAdded, 9);
      expect(bursts.first.score, greaterThanOrEqualTo(kRobustZThreshold));
      expect(r.teachers.single.teacher, 'Dr X');
      expect(r.teachers.single.burstCount, 1);
    });

    test('a long gap with proportional hours is NOT flagged', () {
      final h = series([
        [0, 3, 3],
        [1, 4, 4],
        [2, 5, 5],
        [3, 6, 6],
        [4, 7, 7],
        [11, 14, 14], // 7 days away, 7 hours: normal pace
      ]);
      expect(detectUpdateAnomalies(h).isEmpty, isTrue);
    });

    test('steady updates give no anomalies', () {
      final h = series([
        [0, 3, 3],
        [1, 4, 4],
        [2, 5, 5],
        [3, 6, 6],
        [4, 7, 7],
        [5, 8, 8],
      ]);
      expect(detectUpdateAnomalies(h).isEmpty, isTrue);
    });

    test('too little history: nothing is judged', () {
      final h = series([
        [0, 3, 3],
        [1, 4, 4],
        [2, 14, 14],
      ]);
      expect(detectUpdateAnomalies(h).isEmpty, isTrue);
    });
  });

  group('absence spikes', () {
    test('4 absences in a row after a perfect record is flagged', () {
      final h = series([
        [0, 6, 6],
        [1, 7, 7],
        [2, 8, 8],
        [3, 9, 9],
        [4, 10, 10],
        [5, 10, 14], // 4 new hours, all absent
      ]);
      final r = detectUpdateAnomalies(h);
      final spikes = r.anomalies
          .where((a) => a.kind == AnomalyKind.absenceSpike)
          .toList();
      expect(spikes, hasLength(1));
      expect(spikes.first.absencesAdded, 4);
      expect(spikes.first.score, greaterThan(2)); // p < 0.01
    });

    test('a normal absence on a patchy record is not flagged', () {
      final h = series([
        [0, 4, 6],
        [1, 5, 7],
        [2, 6, 8],
        [3, 6, 9],
        [4, 7, 10],
        [5, 7, 11],
      ]);
      expect(
        detectUpdateAnomalies(
          h,
        ).anomalies.where((a) => a.kind == AnomalyKind.absenceSpike),
        isEmpty,
      );
    });
  });
}
