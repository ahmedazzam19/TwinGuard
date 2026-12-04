import 'package:flutter/material.dart';

import 'attendance_engine.dart';
import 'attendance_settings.dart';
import 'cms_webview_screen.dart' show ParsedCourseRow;

const Map<AttendanceRisk, int> _riskOrder = {
  AttendanceRisk.critical: 0,
  AttendanceRisk.caution: 1,
  AttendanceRisk.safe: 2,
  AttendanceRisk.noData: 3,
};

Color _riskColor(AttendanceRisk r) {
  switch (r) {
    case AttendanceRisk.safe:
      return Colors.green.shade700;
    case AttendanceRisk.caution:
      return Colors.orange.shade800;
    case AttendanceRisk.critical:
      return Colors.red.shade700;
    case AttendanceRisk.noData:
      return Colors.grey.shade600;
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
      appBar: AppBar(title: const Text('Attendance planner')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Required attendance',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              for (final t in _thresholds)
                ButtonSegment<int>(value: t, label: Text('$t%')),
            ],
            selected: {_threshold},
            onSelectionChanged: (s) => AttendanceSettings.set(s.first),
          ),
          const SizedBox(height: 16),
          _SummaryCard(items: items, threshold: _threshold),
          const SizedBox(height: 16),
          for (final item in items)
            _CourseCard(key: ValueKey(item.row.courseName), item: item),
          const SizedBox(height: 4),
          Text(
            'All numbers are credit hours from the CMS, not class counts. '
            'Pick the percentage that applies to you and confirm the exact '
            'rule in the Bahria student handbook or with your department.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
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
    final color = _riskColor(level);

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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 4),
                  Text(detail),
                ],
              ],
            ),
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

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    row.courseName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _riskLabel(a.risk),
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (teacher != null && teacher.isNotEmpty)
              Text(
                teacher,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
            const SizedBox(height: 12),
            if (a.hasData) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (a.percent / 100).clamp(0.0, 1.0).toDouble(),
                  minHeight: 8,
                  color: color,
                  backgroundColor: color.withValues(alpha: 0.15),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${a.percent.toStringAsFixed(1)}%  ·  '
                    '${a.attended}/${a.held} hrs',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Limit ${a.threshold}%',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Text(_message(a)),
            if (a.hasData)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                title: const Text(
                  'What if I skip some hours?',
                  style: TextStyle(fontSize: 14),
                ),
                childrenPadding: const EdgeInsets.only(bottom: 8),
                children: [
                  Slider(
                    value: missed.toDouble(),
                    min: 0,
                    max: maxMiss.toDouble(),
                    divisions: maxMiss,
                    label: _hrs(missed),
                    onChanged: (v) => setState(() => _missed = v),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      missed == 0
                          ? 'Move the slider to see the effect.'
                          : 'Missing the next ${_hrs(missed)} → '
                                '${whatIfPercent.toStringAsFixed(1)}%'
                                '${whatIfOk ? ' (still safe)' : ' (below ${a.threshold}%)'}',
                      style: TextStyle(
                        color: missed == 0
                            ? null
                            : (whatIfOk
                                  ? Colors.green.shade700
                                  : Colors.red.shade700),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            else
              const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
