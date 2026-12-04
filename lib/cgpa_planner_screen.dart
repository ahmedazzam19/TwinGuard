import 'package:flutter/material.dart';

import 'academic_record.dart';
import 'cms_data_store.dart';

class CgpaPlannerScreen extends StatefulWidget {
  const CgpaPlannerScreen({super.key});

  @override
  State<CgpaPlannerScreen> createState() => _CgpaPlannerScreenState();
}

class _CgpaPlannerScreenState extends State<CgpaPlannerScreen> {
  static const List<String> _assumeGrades = ['B-', 'B', 'B+', 'A-', 'A'];
  static const List<String> _retakeGrades = ['B', 'B+', 'A-', 'A'];

  late Future<AcademicRecord?> _future = CmsDataStore().loadRecord();

  /// Grade chosen per current course (course code to letter grade).
  final Map<String, String> _grades = {};

  /// Course codes ticked in the retake simulator.
  final Set<String> _picked = {};

  String _assumeAll = 'B';
  String _retakeGrade = 'B';

  Future<void> _reload() async {
    final f = CmsDataStore().loadRecord();
    setState(() => _future = f);
    await f;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CGPA planner')),
      body: FutureBuilder<AcademicRecord?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final record = snap.data;
          if (record == null || record.effectiveCourses.isEmpty) {
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: const [
                  _InfoCard(
                    icon: Icons.school_outlined,
                    text:
                        'No results saved yet. Sign in again and your '
                        'provisional result will be fetched from the CMS '
                        'together with your attendance.',
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: _content(context, record),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _content(BuildContext context, AcademicRecord r) {
    final titleStyle = Theme.of(context).textTheme.titleSmall;
    final retakes = retakeCandidates(
      r,
      assumedPoints: kGradePoints[_retakeGrade]!,
    );
    final shown = retakes.take(8).toList();
    final picks = retakes
        .where((c) => _picked.contains(c.course.code))
        .toList();
    final retakeGain = picks.fold<double>(0, (s, p) => s + p.gainQualityPoints);

    return [
      _summaryCard(context, r),
      const SizedBox(height: 16),
      if (r.currentSemester != null) ...[
        Text('Targets for ${r.currentSemester!.name}', style: titleStyle),
        const SizedBox(height: 8),
        _targetsCard(r),
        const SizedBox(height: 16),
        Text(
          'What if... (${r.currentSemester!.name} grades)',
          style: titleStyle,
        ),
        const SizedBox(height: 8),
        _whatIfCard(context, r, retakeGain),
        const SizedBox(height: 16),
      ],
      Text('Retake simulator', style: titleStyle),
      const SizedBox(height: 8),
      _retakeCard(context, r, shown, picks),
      const SizedBox(height: 16),
      Text('GPA by semester', style: titleStyle),
      const SizedBox(height: 8),
      _trendCard(r),
      const SizedBox(height: 12),
      Text(
        'Calculated on your phone from the provisional result in the CMS. '
        'A retaken course replaces the earlier grade, which matches how your '
        'CGPA is calculated there. Provisional results can change.',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
      ),
    ];
  }

  // ---- summary -------------------------------------------------------------

  Widget _summaryCard(BuildContext context, AcademicRecord r) {
    final margin = r.cgpa - kMinCgpaForDegree;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('CGPA', style: Theme.of(context).textTheme.labelLarge),
                Text(
                  r.cgpa.toStringAsFixed(2),
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r.creditsCounted.toStringAsFixed(0)} credit hours counted',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    margin >= 0
                        ? '${margin.toStringAsFixed(2)} above the '
                              '${kMinCgpaForDegree.toStringAsFixed(2)} minimum '
                              'for an undergraduate degree'
                        : '${(-margin).toStringAsFixed(2)} below the '
                              '${kMinCgpaForDegree.toStringAsFixed(2)} minimum '
                              'for an undergraduate degree',
                    style: TextStyle(
                      color: margin >= 0
                          ? Colors.green.shade700
                          : Colors.red.shade700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Check the minimum for your own programme.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- targets -------------------------------------------------------------

  Widget _targetsCard(AcademicRecord r) {
    final base = (r.cgpa * 10).floor();
    final targets = [for (var i = 1; i <= 3; i++) (base + i) / 10];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${r.currentCredits.toStringAsFixed(0)} credit hours in progress',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
            ),
            const SizedBox(height: 8),
            for (final t in targets) _targetRow(r, t),
          ],
        ),
      ),
    );
  }

  Widget _targetRow(AcademicRecord r, double target) {
    final res = requiredGpaFor(r, target);
    String text;
    Color color;
    switch (res.status) {
      case GpaTargetStatus.alreadySecure:
        text = 'Already secured';
        color = Colors.green.shade700;
        break;
      case GpaTargetStatus.feasible:
        text =
            'Need a GPA of ${res.requiredGpa.toStringAsFixed(2)} this semester';
        color = res.requiredGpa > 3.67
            ? Colors.orange.shade800
            : Colors.green.shade700;
        break;
      case GpaTargetStatus.unreachable:
        text =
            'Not reachable this semester (best case '
            '${res.maxCgpa.toStringAsFixed(2)}). Retakes could help.';
        color = Colors.red.shade700;
        break;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              'CGPA ${target.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Text(text, style: TextStyle(color: color)),
          ),
        ],
      ),
    );
  }

  // ---- what-if grades ------------------------------------------------------

  Widget _whatIfCard(
    BuildContext context,
    AcademicRecord r,
    double retakeGain,
  ) {
    final courses = r.currentCourses;
    final plan = [
      for (final c in courses)
        PlannedCourse(c.credits, kGradePoints[_grades[c.code] ?? _assumeAll]!),
    ];
    final proj = projectSemester(r, plan, extraQualityPoints: retakeGain);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Assume the same grade in every course',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: [
                for (final g in _assumeGrades)
                  ButtonSegment<String>(value: g, label: Text(g)),
              ],
              selected: {_assumeAll},
              onSelectionChanged: (s) => setState(() {
                _assumeAll = s.first;
                _grades.clear();
              }),
            ),
            const SizedBox(height: 8),
            for (final c in courses)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${c.title} (${c.credits.toStringAsFixed(0)} cr)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownButton<String>(
                    value: _grades[c.code] ?? _assumeAll,
                    items: [
                      for (final g in kGradeOrder)
                        DropdownMenuItem(value: g, child: Text(g)),
                    ],
                    onChanged: (g) {
                      if (g != null) setState(() => _grades[c.code] = g);
                    },
                  ),
                ],
              ),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _stat('Semester GPA', proj.semesterGpa.toStringAsFixed(2)),
                _stat(
                  'Projected CGPA',
                  proj.cgpa.toStringAsFixed(2),
                  sub: 'now ${r.cgpa.toStringAsFixed(2)}',
                ),
              ],
            ),
            if (retakeGain > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Includes the retakes ticked below.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, {String? sub}) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        Text(
          value,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        if (sub != null)
          Text(
            sub,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),
      ],
    );
  }

  // ---- retake simulator ----------------------------------------------------

  Widget _retakeCard(
    BuildContext context,
    AcademicRecord r,
    List<RetakeCandidate> shown,
    List<RetakeCandidate> picks,
  ) {
    final after = cgpaAfterRetakes(r, picks);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'If I retake a course and earn',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: [
                for (final g in _retakeGrades)
                  ButtonSegment<String>(value: g, label: Text(g)),
              ],
              selected: {_retakeGrade},
              onSelectionChanged: (s) => setState(() => _retakeGrade = s.first),
            ),
            const SizedBox(height: 8),
            if (shown.isEmpty)
              const Text('No course has a grade below that.')
            else
              for (final c in shown)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _picked.contains(c.course.code),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _picked.add(c.course.code);
                    } else {
                      _picked.remove(c.course.code);
                    }
                  }),
                  title: Text(c.course.title),
                  subtitle: Text(
                    '${c.course.code} · ${c.course.grade} to $_retakeGrade · '
                    '${c.course.credits.toStringAsFixed(0)} cr',
                  ),
                  secondary: Text(
                    '+${(c.gainQualityPoints / r.creditsCounted).toStringAsFixed(3)}',
                    style: TextStyle(
                      color: Colors.green.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            const Divider(),
            Text(
              picks.isEmpty
                  ? 'Tick courses to see the new CGPA.'
                  : 'Retaking ${picks.length} course${picks.length == 1 ? '' : 's'}: '
                        'CGPA ${r.cgpa.toStringAsFixed(2)} to ${after.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Check the university repeat policy first: which grades can be '
              'repeated, how many courses, and whether the new grade is '
              'capped. Retaking also costs time and fees.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // ---- trend ---------------------------------------------------------------

  Widget _trendCard(AcademicRecord r) {
    final trend = r.trend;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            for (final t in trend)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          'GPA ${t.gpa.toStringAsFixed(2)}'
                          '${t.cgpa == null ? '' : ' · CGPA ${t.cgpa!.toStringAsFixed(2)}'}',
                          style: TextStyle(
                            color: Colors.grey.shade700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: (t.gpa / 4).clamp(0.0, 1.0).toDouble(),
                        minHeight: 8,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}
