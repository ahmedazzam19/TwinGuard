import 'package:flutter/material.dart';

import 'attendance_history.dart';
import 'attendance_settings.dart';
import 'cms_data_store.dart';
import 'snapshot_store.dart';

// ---------------------------------------------------------------------------
// Small formatting helpers (no intl package needed)
// ---------------------------------------------------------------------------

const List<String> _weekdayShort = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];
const List<String> _monthShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _time(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

String _when(DateTime d, DateTime now) {
  final diff = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'Today ${_time(d)}';
  if (diff == 1) return 'Yesterday ${_time(d)}';
  return '${_weekdayShort[d.weekday - 1]} ${d.day} '
      '${_monthShort[d.month - 1]}, ${_time(d)}';
}

Color _severityColor(ChangeSeverity s) {
  switch (s) {
    case ChangeSeverity.info:
      return Colors.blueGrey.shade600;
    case ChangeSeverity.good:
      return Colors.green.shade700;
    case ChangeSeverity.warning:
      return Colors.orange.shade800;
    case ChangeSeverity.critical:
      return Colors.red.shade700;
  }
}

IconData _kindIcon(ChangeKind k) {
  switch (k) {
    case ChangeKind.newAbsence:
      return Icons.person_off_outlined;
    case ChangeKind.present:
      return Icons.check_circle_outline;
    case ChangeKind.absenceRemoved:
      return Icons.thumb_up_alt_outlined;
    case ChangeKind.attendedDropped:
    case ChangeKind.heldDropped:
      return Icons.report_problem_outlined;
    case ChangeKind.dataError:
      return Icons.bug_report_outlined;
    case ChangeKind.thresholdCrossed:
      return Icons.trending_down;
    case ChangeKind.thresholdRecovered:
      return Icons.trending_up;
    case ChangeKind.bulkUpdate:
      return Icons.layers_outlined;
    case ChangeKind.courseAdded:
      return Icons.add_circle_outline;
    case ChangeKind.courseRemoved:
      return Icons.remove_circle_outline;
  }
}

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

class _InsightsData {
  const _InsightsData(this.snapshots, this.courseDays);
  final List<AttendanceSnapshot> snapshots;

  /// Weekdays each course meets (from the timetable), or null if unknown.
  final Map<String, Set<int>>? courseDays;
}

class AttendanceInsightsScreen extends StatefulWidget {
  const AttendanceInsightsScreen({super.key});

  @override
  State<AttendanceInsightsScreen> createState() =>
      _AttendanceInsightsScreenState();
}

class _AttendanceInsightsScreenState extends State<AttendanceInsightsScreen> {
  late Future<_InsightsData> _future;
  bool _showRoutine = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_InsightsData> _load() async {
    final snapshots = await SnapshotStore().loadAll();
    final timetable = await CmsDataStore().loadTimetable();
    return _InsightsData(snapshots, timetable?.courseDays());
  }

  /// Re-reads the saved history. (It does not contact the CMS.)
  Future<void> _reload() async {
    final f = _load();
    setState(() => _future = f);
    await f;
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Insights'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Changes'),
              Tab(text: 'Patterns'),
            ],
          ),
        ),
        body: FutureBuilder<_InsightsData>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final loaded = snap.data;
            final data = loaded?.snapshots ?? const <AttendanceSnapshot>[];
            return ValueListenableBuilder<int>(
              valueListenable: AttendanceSettings.threshold,
              builder: (context, threshold, _) => TabBarView(
                children: [
                  _ChangesTab(
                    snapshots: data,
                    threshold: threshold,
                    showRoutine: _showRoutine,
                    onToggleRoutine: () =>
                        setState(() => _showRoutine = !_showRoutine),
                    onRefresh: _reload,
                  ),
                  _PatternsTab(
                    snapshots: data,
                    courseDays: loaded?.courseDays,
                    onRefresh: _reload,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Changes tab
// ---------------------------------------------------------------------------

class _ChangesTab extends StatelessWidget {
  const _ChangesTab({
    required this.snapshots,
    required this.threshold,
    required this.showRoutine,
    required this.onToggleRoutine,
    required this.onRefresh,
  });

  final List<AttendanceSnapshot> snapshots;
  final int threshold;
  final bool showRoutine;
  final VoidCallback onToggleRoutine;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final children = <Widget>[];

    if (snapshots.isEmpty) {
      children.add(
        const _InfoCard(
          icon: Icons.history,
          text:
              'No attendance saved yet. Sign in to fetch your attendance '
              'and this page will start tracking changes.',
        ),
      );
    } else {
      children.add(
        Text(
          'Last checked ${_when(snapshots.last.takenAt, now)} · '
          '${snapshots.length} snapshot${snapshots.length == 1 ? '' : 's'} saved',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
        ),
      );
      children.add(const SizedBox(height: 12));

      if (snapshots.length < 2) {
        children.add(
          const _InfoCard(
            icon: Icons.history,
            text:
                'First snapshot saved. Changes will appear here the next '
                'time your attendance changes in the CMS.',
          ),
        );
      } else {
        final feed = buildChangeFeed(snapshots, threshold: threshold);
        final visible = showRoutine
            ? feed
            : feed.where((c) => !c.isRoutine).toList();

        children.add(
          Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              label: const Text('Show routine updates'),
              selected: showRoutine,
              onSelected: (_) => onToggleRoutine(),
            ),
          ),
        );
        children.add(const SizedBox(height: 8));

        if (visible.isEmpty) {
          children.add(
            _InfoCard(
              icon: Icons.check_circle_outline,
              text:
                  'No changes or problems found across your last '
                  '${snapshots.length} checks.',
            ),
          );
        } else {
          for (final c in visible) {
            children.add(_ChangeTile(change: c, now: now));
          }
        }
      }
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: children,
      ),
    );
  }
}

class _ChangeTile extends StatelessWidget {
  const _ChangeTile({required this.change, required this.now});
  final AttendanceChange change;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final color = _severityColor(change.severity);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(_kindIcon(change.kind), color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(change.message),
                  const SizedBox(height: 4),
                  Text(
                    '${_when(change.detectedAt, now)} · changed since '
                    '${_when(change.since, now)}',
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
}

// ---------------------------------------------------------------------------
// Patterns tab
// ---------------------------------------------------------------------------

class _PatternsTab extends StatelessWidget {
  const _PatternsTab({
    required this.snapshots,
    required this.courseDays,
    required this.onRefresh,
  });

  final List<AttendanceSnapshot> snapshots;
  final Map<String, Set<int>>? courseDays;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    if (snapshots.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: const [
            _InfoCard(
              icon: Icons.insights_outlined,
              text:
                  'No attendance saved yet. Sign in to fetch your '
                  'attendance and patterns will appear here.',
            ),
          ],
        ),
      );
    }

    final latest = snapshots.last;
    final pattern = weekdayPattern(snapshots, courseDays: courseDays);
    final insights = buildInsights(latest: latest, pattern: pattern);
    final byCourse = absenceByCourse(latest);
    final maxAbsent = byCourse.fold<int>(
      0,
      (m, c) => c.absent > m ? c.absent : m,
    );
    final titleStyle = Theme.of(context).textTheme.titleSmall;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          for (final text in insights)
            _InfoCard(icon: Icons.lightbulb_outline, text: text),
          const SizedBox(height: 8),
          Text('Absent hours by course', style: titleStyle),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  for (final c in byCourse)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  c.course,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${c.absent} of ${c.held} hrs · '
                                '${c.ratePercent.toStringAsFixed(0)}%',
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
                              value: maxAbsent == 0 ? 0 : c.absent / maxAbsent,
                              minHeight: 8,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Absences by weekday', style: titleStyle),
          const SizedBox(height: 8),
          if (pattern.hasEnoughData)
            _WeekdayChart(pattern: pattern)
          else
            _InfoCard(
              icon: Icons.hourglass_empty,
              text:
                  'Not enough data yet (${pattern.snapshotCount} '
                  'check${pattern.snapshotCount == 1 ? '' : 's'} saved). '
                  'Open the app on most class days and this chart fills in '
                  'after a few absences.',
            ),
          const SizedBox(height: 12),
          Text(
            'The CMS only reports totals, not dates. Weekdays are estimated '
            'from when you checked in, assuming classes run roughly '
            '8:30 to 17:00, so treat them as a guide rather than a record.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}

class _WeekdayChart extends StatelessWidget {
  const _WeekdayChart({required this.pattern});
  final WeekdayPattern pattern;

  String get _confidenceText {
    switch (pattern.confidence) {
      case PatternConfidence.good:
        return 'Good';
      case PatternConfidence.medium:
        return 'Medium';
      case PatternConfidence.low:
        return 'Low (days are mostly guessed because check-ins are far apart)';
    }
  }

  @override
  Widget build(BuildContext context) {
    // Mon to Fri always; Saturday and Sunday only if something landed there.
    final days = <int>[
      1,
      2,
      3,
      4,
      5,
      if ((pattern.hoursByWeekday[6] ?? 0) > 0) 6,
      if ((pattern.hoursByWeekday[7] ?? 0) > 0) 7,
    ];
    final maxVal = days.fold<double>(
      0,
      (m, d) =>
          (pattern.hoursByWeekday[d] ?? 0) > m ? pattern.hoursByWeekday[d]! : m,
    );
    final barColor = Theme.of(context).colorScheme.primary;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final d in days)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            (pattern.hoursByWeekday[d] ?? 0).toStringAsFixed(1),
                            style: const TextStyle(fontSize: 11),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                            height: maxVal == 0
                                ? 4
                                : 4 +
                                      96 *
                                          ((pattern.hoursByWeekday[d] ?? 0) /
                                              maxVal),
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _weekdayShort[d - 1],
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Confidence: $_confidenceText',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              '${pattern.pinpointedHours.toStringAsFixed(0)} of '
              '${pattern.attributedHours.toStringAsFixed(0)} absent hours '
              'matched exactly one class day.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared widget
// ---------------------------------------------------------------------------

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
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
