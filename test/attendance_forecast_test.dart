import 'package:flutter_test/flutter_test.dart';

// If your package name in pubspec.yaml is not `cms_twin`, change these imports.
import 'package:cms_twin/attendance_history.dart';
import 'package:cms_twin/attendance_forecast.dart';

/// Weekly snapshots of ONE course. Each entry is [attended, held].
List<AttendanceSnapshot> weekly(List<List<int>> vals, {String name = 'DS'}) {
  final t0 = DateTime(2026, 11, 1, 18);
  return [
    for (var i = 0; i < vals.length; i++)
      AttendanceSnapshot(
        takenAt: t0.add(Duration(days: 7 * i)),
        courses: [
          CourseSnapshot(name: name, attended: vals[i][0], held: vals[i][1]),
        ],
      ),
  ];
}

void main() {
  group('forecastCourse', () {
    test('perfect attendance: very low risk', () {
      final h = weekly([
        [3, 3],
        [6, 6],
        [9, 9],
        [12, 12],
        [15, 15],
      ]);
      final f = forecastCourse(h, 'DS', hoursAhead: 12)!;
      expect(f.probBelowThreshold, lessThan(0.01));
      expect(f.risk, ForecastRisk.low);
      expect(f.expectedPercent, greaterThan(95));
      expect(f.expectedPercent, lessThanOrEqualTo(100));
    });

    test('heavy absences: certain to end below 80%', () {
      final h = weekly([
        [3, 3],
        [5, 6],
        [6, 9],
        [7, 12],
        [8, 15],
      ]);
      final f = forecastCourse(h, 'DS', hoursAhead: 12)!;
      // Even attending every remaining hour gives 20/27 = 74%.
      expect(f.probBelowThreshold, 1);
      expect(f.risk, ForecastRisk.high);
      expect(f.worstCasePercent, lessThanOrEqualTo(f.expectedPercent));
      expect(f.trendPerWeek!, lessThan(0));
    });

    test('recent absences raise the risk compared with old ones', () {
      final good = weekly([
        [3, 3],
        [6, 6],
        [9, 9],
        [12, 12],
        [14, 15],
      ]);
      final bad = weekly([
        [3, 3],
        [5, 6],
        [7, 9],
        [9, 12],
        [11, 15],
      ]);
      final a = forecastCourse(good, 'DS', hoursAhead: 15)!;
      final b = forecastCourse(bad, 'DS', hoursAhead: 15)!;
      expect(b.probBelowThreshold, greaterThan(a.probBelowThreshold));
      expect(b.absenceRate, greaterThan(a.absenceRate));
    });

    test('unknown course or empty history gives null', () {
      expect(forecastCourse(const [], 'DS'), isNull);
      expect(
        forecastCourse(
          weekly([
            [3, 3],
          ]),
          'Nope',
        ),
        isNull,
      );
    });

    test('hours ahead is estimated from the accrual rate when not given', () {
      final h = weekly([
        [3, 3],
        [6, 6],
        [9, 9],
        [12, 12],
        [15, 15],
      ]);
      // 12 hours over 28 days, 28-day horizon => 12 more hours.
      final f = forecastCourse(h, 'DS')!;
      expect(f.hoursAhead, 12);
      expect(f.hoursAheadIsAssumed, isFalse);
    });

    test(
      'a single snapshot falls back to an assumed horizon, low confidence',
      () {
        final f = forecastCourse(
          weekly([
            [8, 10],
          ]),
          'DS',
        )!;
        expect(f.hoursAheadIsAssumed, isTrue);
        expect(f.confidence, ForecastConfidence.low);
        expect(f.probBelowThreshold, inInclusiveRange(0, 1));
      },
    );
  });

  group('forecastAll', () {
    test('sorts the riskiest course first', () {
      final t0 = DateTime(2026, 11, 1, 18);
      final snaps = [
        for (var i = 0; i < 5; i++)
          AttendanceSnapshot(
            takenAt: t0.add(Duration(days: 7 * i)),
            courses: [
              CourseSnapshot(
                name: 'Safe',
                attended: 3 * (i + 1),
                held: 3 * (i + 1),
              ),
              CourseSnapshot(
                name: 'Risky',
                attended: [3, 5, 6, 7, 8][i],
                held: 3 * (i + 1),
              ),
            ],
          ),
      ];
      final out = forecastAll(
        snaps,
        hoursAheadByCourse: {'Safe': 12, 'Risky': 12},
      );
      expect(out.first.course, 'Risky');
      expect(out.last.course, 'Safe');
    });
  });

  group('backtestForecast', () {
    test('needs at least 4 snapshots', () {
      final b = backtestForecast(
        weekly([
          [3, 3],
          [6, 6],
        ]),
      );
      expect(b.samples, 0);
      expect(b.beatsBaseline, isFalse);
    });

    test('scores walk-forward predictions', () {
      final h = weekly([
        [3, 3],
        [5, 6],
        [7, 9],
        [9, 12],
        [11, 15],
        [13, 18],
      ]);
      final b = backtestForecast(h);
      expect(b.samples, 3); // cut-offs at snapshots 2, 3 and 4
      expect(b.modelMae, inInclusiveRange(0, 100));
      expect(b.baselineMae, inInclusiveRange(0, 100));
    });
  });
}
