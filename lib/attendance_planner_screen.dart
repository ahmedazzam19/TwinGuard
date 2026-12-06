import 'package:flutter/material.dart';

import 'attendance_engine.dart';
import 'attendance_settings.dart';
import 'cms_webview_screen.dart' show ParsedCourseRow;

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

const Map<AttendanceRisk, int> _riskOrder = {
  AttendanceRisk.critical: 0,
  AttendanceRisk.caution: 1,
  AttendanceRisk.safe: 2,
  AttendanceRisk.noData: 3,
};

Color _riskColor(AttendanceRisk r) {
  switch (r) {
    case AttendanceRisk.safe:
      return _C.green;
    case AttendanceRisk.caution:
      return _C.amber;
    case AttendanceRisk.critical:
      return _C.red;
    case AttendanceRisk.noData:
      return _C.sub;
  }
}

String _riskLabel(AttendanceRisk r) {
  switch (r) {
    case AttendanceRisk.safe:
      return 'Safe';
    case AttendanceRisk.caution:
      return 'Close to limit';
    case AttendanceRisk.critical:
      return 'Below limit';
    case AttendanceRisk.noData:
      return 'No data yet';
  }
}

String _hrs(int n) => '$n hr${n == 1 ? '' : 's'}';

String _courses(int n) => '$n course${n == 1 ? '' : 's'}';

class _PlannerItem {
  _PlannerItem(this.row, this.advice);
  final ParsedCourseRow row;
  final AttendanceAdvice advice;
}

class AttendancePlannerScreen extends StatefulWidget {
  const AttendancePlannerScreen({super.key, required this.rows});

  /// The rows you already fetch from the CMS.
  final List<ParsedCourseRow> rows;

  @override
  State<AttendancePlannerScreen> createState() =>
      _AttendancePlannerScreenState();
}

class _AttendancePlannerScreenState extends State<AttendancePlannerScreen> {
  static const List<int> _thresholds = [70, 75, 80];

  // Conservative default: if the real rule is looser you get a harmless early
  // warning; if it were stricter, a looser default could cost you an exam.
  int get _threshold => AttendanceSettings.threshold.value;

  @override
  void initState() {
    super.initState();
    AttendanceSettings.threshold.addListener(_onThresholdChanged);
  }

  @override
  void dispose() {
    AttendanceSettings.threshold.removeListener(_onThresholdChanged);
    super.dispose();
  }

  void _onThresholdChanged() {
    if (mounted) setState(() {});
  }

  List<_PlannerItem> _buildItems() {
    final items = widget.rows
        .map(
          (r) => _PlannerItem(
            r,
            AttendanceAdvice(
              attended: r.hoursAttended,
              held: r.hoursHeld,
              threshold: _threshold,
            ),
          ),
        )
        .toList();
    items.sort((a, b) {
      final byRisk = _riskOrder[a.advice.risk]!.compareTo(
        _riskOrder[b.advice.risk]!,
      );
      if (byRisk != 0) return byRisk;
      return a.advice.canMiss.compareTo(b.advice.canMiss);
    });
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems();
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
                    _C.primary.withValues(alpha: 0.22),
                    _C.primary.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 8, 4, 18),
                  child: Text(
                    'Attendance planner',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                      color: _C.ink,
                      height: 1.0,
                    ),
                  ),
                ),
                _SummaryCard(items: items, threshold: _threshold),
                const SizedBox(height: 22),
                _thresholdPicker(),
                const SizedBox(height: 22),
                for (final item in items)
                  _CourseCard(key: ValueKey(item.row.courseName), item: item),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _C.chip,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: _C.primary,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'All numbers are credit hours from the CMS, not class counts. '
                          'Pick the percentage that applies to you and confirm the exact '
                          'rule in the Bahria student handbook or with your department.',
                          style: TextStyle(
                            color: _C.sub,
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thresholdPicker() {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Required attendance',
            style: TextStyle(
              color: _C.sub,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: _C.chip,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                for (final t in _thresholds)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => AttendanceSettings.set(t),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t == _threshold ? _C.ink : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '$t%',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                            color: t == _threshold ? _C.lime : _C.sub,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.items, required this.threshold});
  final List<_PlannerItem> items;
  final int threshold;

  @override
  Widget build(BuildContext context) {
    final critical = items
        .where((i) => i.advice.risk == AttendanceRisk.critical)
        .length;
    final caution = items
        .where((i) => i.advice.risk == AttendanceRisk.caution)
        .length;

    final String headline;
    final AttendanceRisk level;
    final IconData icon;
    if (critical > 0) {
      headline = '${_courses(critical)} below $threshold%';
      level = AttendanceRisk.critical;
      icon = Icons.warning_amber_rounded;
    } else if (caution > 0) {
      headline = '${_courses(caution)} close to the limit';
      level = AttendanceRisk.caution;
      icon = Icons.error_outline;
    } else {
      headline = 'You are safe in every course';
      level = AttendanceRisk.safe;
      icon = Icons.check_circle_outline;
    }
    // brighter accents so they read well on the dark card
    final Color accent = level == AttendanceRisk.critical
        ? const Color(0xFFFF8A8F)
        : level == AttendanceRisk.caution
        ? const Color(0xFFFBBF24)
        : _C.lime;

    // Items are sorted by risk, then by hours you can still miss, so the
    // first course with data is the tightest one.
    _PlannerItem? tightest;
    for (final i in items) {
      if (i.advice.hasData) {
        tightest = i;
        break;
      }
    }

    String? detail;
    if (tightest != null) {
      final a = tightest.advice;
      detail = a.isBelowThreshold
          ? 'Most urgent: ${tightest.row.courseName} (attend the next '
                '${_hrs(a.mustAttend)} without missing any).'
          : 'Tightest: ${tightest.row.courseName} (can miss only '
                '${_hrs(a.canMiss)}).';
    }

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
            color: _C.ink.withValues(alpha: 0.30),
            blurRadius: 28,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -50,
            top: -60,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.12),
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, color: _C.ink, size: 26),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                        letterSpacing: -0.5,
                        height: 1.2,
                      ),
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        detail,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CourseCard extends StatefulWidget {
  const _CourseCard({super.key, required this.item});
  final _PlannerItem item;

  @override
  State<_CourseCard> createState() => _CourseCardState();
}

class _CourseCardState extends State<_CourseCard> {
  double _missed = 0;

  String _message(AttendanceAdvice a) {
    switch (a.risk) {
      case AttendanceRisk.noData:
        return 'No classes held yet, so there is nothing to plan.';
      case AttendanceRisk.critical:
        return 'Below ${a.threshold}%. Attend the next ${_hrs(a.mustAttend)} '
            'without missing any to get back to the limit.';
      case AttendanceRisk.caution:
      case AttendanceRisk.safe:
        return a.canMiss == 0
            ? 'No room left. Missing even 1 more hr drops you below '
                  '${a.threshold}%.'
            : 'You can miss ${_hrs(a.canMiss)} more and stay at or above '
                  '${a.threshold}%.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.item.advice;
    final row = widget.item.row;
    final color = _riskColor(a.risk);

    final maxMiss = (a.canMiss + 4).clamp(6, 20).toInt();
    final missed = _missed.clamp(0, maxMiss).toInt();
    final whatIfPercent = a.percentIfMissing(missed);
    final whatIfOk = a.staysAboveIfMissing(missed);

    final teacher = row.teacherName;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: _C.line),
        boxShadow: [
          BoxShadow(
            color: _C.ink.withValues(alpha: 0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.courseName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: _C.ink,
                        letterSpacing: -0.3,
                        height: 1.25,
                      ),
                    ),
                    if (teacher != null && teacher.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        teacher,
                        style: const TextStyle(
                          color: _C.sub,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _riskLabel(a.risk),
                      style: TextStyle(
                        color: color,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (a.hasData) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${a.percent.toStringAsFixed(1)}%',
                  style: TextStyle(
                    color: color,
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.5,
                    height: 1.0,
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${a.attended}/${a.held} hrs',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _C.ink,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final w = box.maxWidth;
                final frac = (a.percent / 100).clamp(0.0, 1.0).toDouble();
                final limitFrac = (a.threshold / 100)
                    .clamp(0.0, 1.0)
                    .toDouble();
                return SizedBox(
                  height: 10,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      Container(
                        width: w * frac,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [color.withValues(alpha: 0.7), color],
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      Positioned(
                        left: w * limitFrac - 1,
                        top: -3,
                        bottom: -3,
                        child: Container(
                          width: 2,
                          decoration: BoxDecoration(
                            color: _C.ink.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Limit ${a.threshold}%',
                style: const TextStyle(
                  color: _C.sub,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              _message(a),
              style: TextStyle(
                color: _C.ink.withValues(alpha: 0.85),
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (a.hasData)
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                iconColor: _C.primary,
                collapsedIconColor: _C.primary,
                title: const Text(
                  'What if I skip some hours?',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _C.primary,
                  ),
                ),
                childrenPadding: const EdgeInsets.only(bottom: 8),
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: _C.ink,
                      inactiveTrackColor: _C.chip,
                      thumbColor: _C.ink,
                      overlayColor: _C.primary.withValues(alpha: 0.15),
                      activeTickMarkColor: _C.lime,
                      inactiveTickMarkColor: _C.primary.withValues(alpha: 0.3),
                      valueIndicatorColor: _C.ink,
                      valueIndicatorTextStyle: const TextStyle(
                        color: _C.lime,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: Slider(
                      value: missed.toDouble(),
                      min: 0,
                      max: maxMiss.toDouble(),
                      divisions: maxMiss,
                      label: _hrs(missed),
                      onChanged: (v) => setState(() => _missed = v),
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: missed == 0
                          ? _C.chip
                          : (whatIfOk ? _C.green : _C.red).withValues(
                              alpha: 0.10,
                            ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      missed == 0
                          ? 'Move the slider to see the effect.'
                          : 'Missing the next ${_hrs(missed)} → '
                                '${whatIfPercent.toStringAsFixed(1)}%'
                                '${whatIfOk ? ' (still safe)' : ' (below ${a.threshold}%)'}',
                      style: TextStyle(
                        color: missed == 0
                            ? _C.sub
                            : (whatIfOk ? _C.green : _C.red),
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            const SizedBox(height: 12),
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
            color: _C.ink.withValues(alpha: 0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}
