import 'package:flutter_test/flutter_test.dart';

// If your package name in pubspec.yaml is not `cms_twin`, change this import.
import 'package:cms_twin/attendance_engine.dart';

AttendanceAdvice adv(int attended, int held, int threshold) =>
    AttendanceAdvice(attended: attended, held: held, threshold: threshold);

void main() {
  group('canMiss (real numbers from the attendance screen)', () {
    test('30/36 hrs', () {
      expect(adv(30, 36, 75).canMiss, 4);
      expect(adv(30, 36, 80).canMiss, 1);
    });
    test('36/36 hrs', () {
      expect(adv(36, 36, 75).canMiss, 12);
      expect(adv(36, 36, 80).canMiss, 9);
    });
    test('22/24 hrs', () {
      expect(adv(22, 24, 75).canMiss, 5);
      expect(adv(22, 24, 80).canMiss, 3);
    });
    test('31/36 hrs', () {
      expect(adv(31, 36, 75).canMiss, 5);
      expect(adv(31, 36, 80).canMiss, 2);
    });
    test('32/35 hrs', () {
      expect(adv(32, 35, 75).canMiss, 7);
      expect(adv(32, 35, 80).canMiss, 5);
    });
  });

  group('boundaries', () {
    test('exactly at the threshold is NOT below it', () {
      final a = adv(24, 30, 80); // exactly 80%
      expect(a.isBelowThreshold, false);
      expect(a.canMiss, 0);
      expect(a.risk, AttendanceRisk.caution);
    });
    test('one hour short is below the threshold', () {
      expect(adv(23, 30, 80).isBelowThreshold, true);
    });
    test('missing exactly canMiss hours is still safe, one more is not', () {
      final a = adv(30, 36, 80); // canMiss == 1
      expect(a.staysAboveIfMissing(1), true);
      expect(a.staysAboveIfMissing(2), false);
    });
  });

  group('mustAttend', () {
    test('below the threshold', () {
      expect(adv(10, 15, 75).mustAttend, 5);
      expect(adv(10, 15, 80).mustAttend, 10);
    });
    test('zero when already fine', () {
      expect(adv(30, 36, 80).mustAttend, 0);
    });
    test('attending mustAttend hours in a row really recovers', () {
      final a = adv(10, 15, 75);
      final n = a.mustAttend;
      expect((a.attended + n) * 100 >= 75 * (a.held + n), true);
      expect((a.attended + n - 1) * 100 >= 75 * (a.held + n - 1), false);
    });
  });

  group('risk and edge cases', () {
    test('no classes held yet (Project II, 0/0)', () {
      final a = adv(0, 0, 80);
      expect(a.hasData, false);
      expect(a.risk, AttendanceRisk.noData);
      expect(a.canMiss, 0);
      expect(a.mustAttend, 0);
      expect(a.percent, 0);
    });
    test('risk levels', () {
      expect(adv(36, 36, 80).risk, AttendanceRisk.safe);
      expect(adv(30, 36, 80).risk, AttendanceRisk.caution); // can miss only 1
      expect(adv(10, 15, 75).risk, AttendanceRisk.critical);
    });
    test('percentIfMissing', () {
      expect(adv(30, 36, 80).percentIfMissing(0), closeTo(83.33, 0.01));
      expect(adv(30, 36, 80).percentIfMissing(4), closeTo(75.0, 0.01));
    });
  });
}
