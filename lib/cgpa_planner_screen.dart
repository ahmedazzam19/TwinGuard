import 'package:flutter/material.dart';

import 'academic_record.dart';
import 'cms_data_store.dart';

// ---- design tokens (UI only) -------------------------------------------------
class _C {
  static const bg = Color(0xFFF5F4FB);
  static const ink = Color(0xFF14112B);
  static const inkSoft = Color(0xFF2E2470);
  static const sub = Color(0xFF6B6A85);
  static const line = Color(0xFFE8E6F4);
  static const chip = Color(0xFFEFEDFB);
  static const primary = Color(0xFF6D5EF5);
  static const lime = Color(0xFFC6F432);
  static const green = Color(0xFF0E9F6E);
  static const amber = Color(0xFFD97706);
  static const red = Color(0xFFE5484D);
}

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

  Widget _header() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(4, 8, 4, 18),
      child: Text(
        'CGPA planner',
        style: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w900,
          letterSpacing: -1,
          color: _C.ink,
          height: 1.0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _C.bg,
      body: Stack(
        children: [
          Positioned(
            top: -90,
            right: -70,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    _C.primary.withOpacity(0.22),
                    _C.primary.withOpacity(0.0),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: FutureBuilder<AcademicRecord?>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(
                    child: CircularProgressIndicator(color: _C.primary),
                  );
                }
                final record = snap.data;
                if (record == null || record.effectiveCourses.isEmpty) {
                  return RefreshIndicator(
                    color: _C.primary,
                    onRefresh: _reload,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                      children: [
                        _header(),
                        const _InfoCard(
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
                  color: _C.primary,
                  onRefresh: _reload,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                    children: [_header(), ..._content(context, record)],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, AcademicRecord r) {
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
      const SizedBox(height: 26),
      if (r.currentSemester != null) ...[
        _SectionTitle('Targets for ${r.currentSemester!.name}'),
        const SizedBox(height: 12),
        _targetsCard(r),
        const SizedBox(height: 26),
        _SectionTitle('What if... (${r.currentSemester!.name} grades)'),
        const SizedBox(height: 12),
        _whatIfCard(context, r, retakeGain),
        const SizedBox(height: 26),
      ],
      const _SectionTitle('Retake simulator'),
      const SizedBox(height: 12),
      _retakeCard(context, r, shown, picks),
      const SizedBox(height: 26),
      const _SectionTitle('GPA by semester'),
      const SizedBox(height: 12),
      _trendCard(r),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _C.chip,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline_rounded, size: 16, color: _C.primary),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Calculated on your phone from the provisional result in the CMS. '
                'A retaken course replaces the earlier grade, which matches how your '
                'CGPA is calculated there. Provisional results can change.',
                style: TextStyle(color: _C.sub, fontSize: 12, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  // ---- summary -------------------------------------------------------------

  Widget _summaryCard(BuildContext context, AcademicRecord r) {
    final margin = r.cgpa - kMinCgpaForDegree;
    final ok = margin >= 0;
    final frac = (r.cgpa / 4).clamp(0.0, 1.0).toDouble();
    final minFrac = (kMinCgpaForDegree / 4).clamp(0.0, 1.0).toDouble();
    return Container(
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_C.ink, _C.inkSoft],
        ),
        boxShadow: [
          BoxShadow(
            color: _C.ink.withOpacity(0.30),
            blurRadius: 28,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -50,
            top: -50,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _C.lime.withOpacity(0.10),
              ),
            ),
          ),
          Positioned(
            right: 24,
            bottom: -56,
            child: Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withOpacity(0.08),
                  width: 12,
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'CGPA',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.65),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${r.creditsCounted.toStringAsFixed(0)} credit hours counted',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    r.cgpa.toStringAsFixed(2),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 64,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -3,
                      height: 1.0,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, left: 6),
                    child: Text(
                      '/ 4.00',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.5),
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, box) {
                  final w = box.maxWidth;
                  return SizedBox(
                    height: 12,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        Container(
                          width: w * frac,
                          decoration: BoxDecoration(
                            color: _C.lime,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        Positioned(
                          left: w * minFrac - 1,
                          top: -4,
                          bottom: -4,
                          child: Container(
                            width: 2,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.8),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      ok ? Icons.verified_rounded : Icons.warning_rounded,
                      size: 18,
                      color: ok ? _C.lime : const Color(0xFFFF8A8F),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ok
                          ? '${margin.toStringAsFixed(2)} above the '
                                '${kMinCgpaForDegree.toStringAsFixed(2)} minimum '
                                'for an undergraduate degree'
                          : '${(-margin).toStringAsFixed(2)} below the '
                                '${kMinCgpaForDegree.toStringAsFixed(2)} minimum '
                                'for an undergraduate degree',
                      style: TextStyle(
                        color: ok ? _C.lime : const Color(0xFFFF8A8F),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Check the minimum for your own programme.',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.55),
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---- targets -------------------------------------------------------------

  Widget _targetsCard(AcademicRecord r) {
    final base = (r.cgpa * 10).floor();
    final targets = [for (var i = 1; i <= 3; i++) (base + i) / 10];
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _C.chip,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.schedule_rounded, size: 14, color: _C.primary),
                const SizedBox(width: 6),
                Text(
                  '${r.currentCredits.toStringAsFixed(0)} credit hours in progress',
                  style: const TextStyle(
                    color: _C.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (final t in targets) _targetRow(r, t),
        ],
      ),
    );
  }

  Widget _targetRow(AcademicRecord r, double target) {
    final res = requiredGpaFor(r, target);
    String text;
    Color color;
    IconData icon;
    switch (res.status) {
      case GpaTargetStatus.alreadySecure:
        text = 'Already secured';
        color = _C.green;
        icon = Icons.check_circle_rounded;
        break;
      case GpaTargetStatus.feasible:
        text =
            'Need a GPA of ${res.requiredGpa.toStringAsFixed(2)} this semester';
        color = res.requiredGpa > 3.67 ? _C.amber : _C.green;
        icon = Icons.trending_up_rounded;
        break;
      case GpaTargetStatus.unreachable:
        text =
            'Not reachable this semester (best case '
            '${res.maxCgpa.toStringAsFixed(2)}). Retakes could help.';
        color = _C.red;
        icon = Icons.block_rounded;
        break;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 5, color: color),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Center(
                child: Text(
                  target.toStringAsFixed(2),
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                    color: _C.ink,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    text,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Icon(icon, color: color, size: 22),
            ),
          ],
        ),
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

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Assume the same grade in every course',
            style: TextStyle(
              color: _C.sub,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          _pills(
            grades: _assumeGrades,
            selected: _assumeAll,
            onChanged: (g) => setState(() {
              _assumeAll = g;
              _grades.clear();
            }),
          ),
          const SizedBox(height: 16),
          for (final c in courses)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${c.title} (${c.credits.toStringAsFixed(0)} cr)',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _C.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.only(left: 12, right: 6),
                    decoration: BoxDecoration(
                      color: _C.chip,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _grades[c.code] ?? _assumeAll,
                        isDense: true,
                        borderRadius: BorderRadius.circular(16),
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: _C.primary,
                        ),
                        style: const TextStyle(
                          color: _C.primary,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                        items: [
                          for (final g in kGradeOrder)
                            DropdownMenuItem(value: g, child: Text(g)),
                        ],
                        onChanged: (g) {
                          if (g != null) setState(() => _grades[c.code] = g);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _stat(
                  'Semester GPA',
                  proj.semesterGpa.toStringAsFixed(2),
                  dark: false,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _stat(
                  'Projected CGPA',
                  proj.cgpa.toStringAsFixed(2),
                  sub: 'now ${r.cgpa.toStringAsFixed(2)}',
                  dark: true,
                ),
              ),
            ],
          ),
          if (retakeGain > 0)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Includes the retakes ticked below.',
                style: TextStyle(color: _C.sub, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, {String? sub, required bool dark}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      decoration: BoxDecoration(
        color: dark ? _C.ink : _C.lime,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: dark
                  ? Colors.white.withOpacity(0.65)
                  : _C.ink.withOpacity(0.7),
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w900,
              color: dark ? _C.lime : _C.ink,
              letterSpacing: -1,
              height: 1.0,
            ),
          ),
          if (sub != null) ...[
            const SizedBox(height: 4),
            Text(
              sub,
              style: TextStyle(
                color: Colors.white.withOpacity(0.55),
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Custom pill selector (replaces the stock segmented button).
  Widget _pills({
    required List<String> grades,
    required String selected,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _C.chip,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          for (final g in grades)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(g),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: g == selected ? _C.ink : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    g,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      color: g == selected ? _C.lime : _C.sub,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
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
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'If I retake a course and earn',
            style: TextStyle(
              color: _C.sub,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          _pills(
            grades: _retakeGrades,
            selected: _retakeGrade,
            onChanged: (g) => setState(() => _retakeGrade = g),
          ),
          const SizedBox(height: 14),
          if (shown.isEmpty)
            const Text(
              'No course has a grade below that.',
              style: TextStyle(color: _C.sub),
            )
          else
            for (final c in shown) _retakeTile(r, c),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _C.ink,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Icon(
                  picks.isEmpty
                      ? Icons.touch_app_rounded
                      : Icons.auto_graph_rounded,
                  color: _C.lime,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    picks.isEmpty
                        ? 'Tick courses to see the new CGPA.'
                        : 'Retaking ${picks.length} course${picks.length == 1 ? '' : 's'}: '
                              'CGPA ${r.cgpa.toStringAsFixed(2)} to ${after.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      fontSize: 13.5,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Check the university repeat policy first: which grades can be '
            'repeated, how many courses, and whether the new grade is '
            'capped. Retaking also costs time and fees.',
            style: TextStyle(color: _C.sub, fontSize: 12, height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _retakeTile(AcademicRecord r, RetakeCandidate c) {
    final on = _picked.contains(c.course.code);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() {
        if (on) {
          _picked.remove(c.course.code);
        } else {
          _picked.add(c.course.code);
        }
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: on ? _C.chip : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: on ? _C.primary : _C.line,
            width: on ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: on ? _C.primary : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: on ? _C.primary : _C.sub.withOpacity(0.5),
                  width: 2,
                ),
              ),
              child: on
                  ? const Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.course.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _C.ink,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${c.course.code} · ${c.course.grade} to $_retakeGrade · '
                    '${c.course.credits.toStringAsFixed(0)} cr',
                    style: const TextStyle(color: _C.sub, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: _C.green.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '+${(c.gainQualityPoints / r.creditsCounted).toStringAsFixed(3)}',
                style: const TextStyle(
                  color: _C.green,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- trend ---------------------------------------------------------------

  Widget _trendCard(AcademicRecord r) {
    final trend = r.trend;
    const barArea = 110.0;
    Color colorFor(double g) => g >= 3.5
        ? _C.green
        : g >= 3.0
        ? _C.primary
        : g >= 2.5
        ? _C.amber
        : _C.red;
    return _Panel(
      child: SizedBox(
        height: 190,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final t in trend)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      t.gpa.toStringAsFixed(2),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color: _C.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: (barArea * (t.gpa / 4).clamp(0.0, 1.0))
                          .clamp(6.0, barArea)
                          .toDouble(),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(10),
                          bottom: Radius.circular(4),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            colorFor(t.gpa),
                            colorFor(t.gpa).withOpacity(0.45),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 14,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          t.name,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: _C.sub,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 14,
                      child: t.cgpa == null
                          ? null
                          : FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'C ${t.cgpa!.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: _C.sub,
                                ),
                              ),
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

// ---- shared UI pieces ------------------------------------------------------

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(
              color: _C.lime,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: _C.ink, spreadRadius: 2)],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: _C.ink,
                letterSpacing: -0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: _C.line),
        boxShadow: [
          BoxShadow(
            color: _C.ink.withOpacity(0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: _C.ink,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: _C.lime),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: _C.ink, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
