import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

// If your package name in pubspec.yaml is not `cms_twin`, change these imports.
import 'package:cms_twin/academic_record.dart';
import 'package:cms_twin/gpa_predictor.dart';

/// Builds a record: one graded semester per GPA (two 3-credit courses each, both
/// earning that GPA), plus an optional in-progress semester of two 3-credit
/// courses.
AcademicRecord record(List<double> gpas, {bool inProgress = true}) {
  final sems = <Map<String, dynamic>>[];
  for (var i = 0; i < gpas.length; i++) {
    sems.add({
      'name': 'S${i + 1}',
      'gpa': gpas[i].toString(),
      'cgpa': gpas[i].toString(),
      'courses': [
        for (var j = 0; j < 2; j++)
          {
            'code': 'C${i}_$j',
            'title': 'Course ${i}_$j',
            'credits': '3',
            'grade': 'B',
            'points': gpas[i].toString(),
          },
      ],
    });
  }
  if (inProgress) {
    sems.add({
      'name': 'Now',
      'courses': [
        for (var j = 0; j < 2; j++)
          {
            'code': 'N$j',
            'title': 'Current $j',
            'credits': '3',
            'grade': 'N/A',
            'points': 'N/A',
          },
      ],
    });
  }
  return AcademicRecord.fromJson(jsonEncode({'semesters': sems}));
}

void main() {
  group('predictNextGpa', () {
    final rising = record([2.6, 2.8, 3.0, 3.1, 3.3]);

    test('rising trend predicts a GPA above the recent average', () {
      final f = predictNextGpa(rising)!;
      expect(f.semestersUsed, 5);
      expect(f.trendPerSemester!, greaterThan(0));
      expect(f.predictedGpa, inInclusiveRange(3.2, 3.6));
      expect(f.lowGpa, lessThan(f.predictedGpa));
      expect(f.highGpa, greaterThan(f.predictedGpa));
      expect(f.highGpa, lessThanOrEqualTo(4.0));
      expect(f.confidence, GpaConfidence.good);
    });

    test('uses the in-progress semester credits and projects the CGPA', () {
      final f = predictNextGpa(rising)!;
      expect(f.semesterCredits, 6);
      expect(f.cgpaMid, greaterThan(f.cgpaNow));
      expect(f.cgpaLow, lessThanOrEqualTo(f.cgpaMid));
      expect(f.cgpaHigh, greaterThanOrEqualTo(f.cgpaMid));
    });

    test('explicit credits override the default', () {
      expect(predictNextGpa(rising, semesterCredits: 18)!.semesterCredits, 18);
    });

    test('probabilityOfReaching behaves sensibly', () {
      final f = predictNextGpa(rising)!;
      expect(f.probabilityOfReaching(2.0), 1); // already secure
      expect(f.probabilityOfReaching(3.5), 0); // needs more than 4.0
      final easy = f.probabilityOfReaching(3.0);
      final harder = f.probabilityOfReaching(3.04);
      expect(easy, greaterThan(0.5));
      expect(harder, lessThanOrEqualTo(easy));
    });

    test('only two semesters: falls back to the mean, low confidence', () {
      final f = predictNextGpa(record([2.8, 3.2], inProgress: false))!;
      expect(f.predictedGpa, closeTo(3.0, 1e-9));
      expect(f.confidence, GpaConfidence.low);
      expect(f.semesterCredits, kDefaultSemesterCredits);
    });

    test('no graded semesters gives null', () {
      expect(predictNextGpa(record([], inProgress: true)), isNull);
    });

    test('prediction never leaves 0..4', () {
      final f = predictNextGpa(record([3.4, 3.7, 3.9, 4.0, 4.0]))!;
      expect(f.predictedGpa, lessThanOrEqualTo(4.0));
      expect(f.highGpa, lessThanOrEqualTo(4.0));
    });
  });

  group('backtestGpa', () {
    test('scores every semester from the 4th onward', () {
      final b = backtestGpa(record([2.6, 2.8, 3.0, 3.1, 3.3]));
      expect(b.samples, 2);
      expect(b.modelMae, greaterThanOrEqualTo(0));
      expect(b.baselineMae, greaterThanOrEqualTo(0));
    });

    test('too few semesters gives no samples', () {
      expect(backtestGpa(record([3.0, 3.1])).samples, 0);
    });
  });
}
