import 'package:flutter/material.dart';

import 'attendance_history.dart';
import 'attendance_settings.dart';
import 'cms_data_store.dart';
import 'snapshot_store.dart';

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
  static const blue = Color(0xFF3B82F6);
}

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
      return _C.blue;
    case ChangeSeverity.good:
      return _C.green;
    case ChangeSeverity.warning:
      return _C.amber;
    case ChangeSeverity.critical:
      return _C.red;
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(22, 22, 22, 16),
                    child: Text(
                      'Insights',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1,
                        color: _C.ink,
                        height: 1.0,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: _C.chip,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: TabBar(
                        dividerColor: Colors.transparent,
                        indicatorSize: TabBarIndicatorSize.tab,
                        indicator: BoxDecoration(
                          color: _C.ink,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        labelColor: _C.lime,
                        unselectedLabelColor: _C.sub,
                        labelStyle: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                        unselectedLabelStyle: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                        splashBorderRadius: BorderRadius.circular(14),
                        tabs: const [
                          Tab(height: 42, text: 'Changes'),
                          Tab(height: 42, text: 'Patterns'),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: FutureBuilder<_InsightsData>(
                      future: _future,
                      builder: (context, snap) {
                        if (snap.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(color: _C.primary),
                          );
                        }
                        final loaded = snap.data;
                        final data =
                            loaded?.snapshots ?? const <AttendanceSnapshot>[];
                        return ValueListenableBuilder<int>(
                          valueListenable: AttendanceSettings.threshold,
                          builder: (context, threshold, _) => TabBarView(
                            children: [
                              _ChangesTab(
                                snapshots: data,
                                threshold: threshold,
                                showRoutine: _showRoutine,
                                onToggleRoutine: () => setState(
                                  () => _showRoutine = !_showRoutine,
                                ),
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
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_C.ink, _C.inkSoft],
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              const Icon(Icons.update_rounded, size: 18, color: _C.lime),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Last checked ${_when(snapshots.last.takenAt, now)} · '
                  '${snapshots.length} snapshot${snapshots.length == 1 ? '' : 's'} saved',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      children.add(const SizedBox(height: 14));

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
              showCheckmark: false,
              avatar: Icon(
                showRoutine
                    ? Icons.visibility_rounded
                    : Icons.visibility_off_outlined,
                size: 16,
                color: showRoutine ? _C.lime : _C.sub,
              ),
              backgroundColor: Colors.white,
              selectedColor: _C.ink,
              labelStyle: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
                color: showRoutine ? Colors.white : _C.sub,
              ),
              side: BorderSide(color: showRoutine ? _C.ink : _C.line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            ),
          ),
        );
        children.add(const SizedBox(height: 12));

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
      color: _C.primary,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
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
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _C.line),
        boxShadow: [
          BoxShadow(
            color: _C.ink.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(_kindIcon(change.kind), color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  change.message,
                  style: const TextStyle(
                    color: _C.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_when(change.detectedAt, now)} · changed since '
                  '${_when(change.since, now)}',
                  style: const TextStyle(color: _C.sub, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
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
        color: _C.primary,
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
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

    return RefreshIndicator(
      color: _C.primary,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          for (final text in insights)
            _InfoCard(icon: Icons.lightbulb_outline, text: text),
          const SizedBox(height: 14),
          const _SectionTitle('Absent hours by course'),
          const SizedBox(height: 12),
          _Panel(
            child: Column(
              children: [
                for (final c in byCourse)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.course,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: _C.ink,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: _C.chip,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${c.absent} of ${c.held} hrs · '
                                '${c.ratePercent.toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  color: _C.primary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: maxAbsent == 0 ? 0 : c.absent / maxAbsent,
                            minHeight: 9,
                            color: _C.primary,
                            backgroundColor: _C.chip,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          const _SectionTitle('Absences by weekday'),
          const SizedBox(height: 12),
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
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _C.chip,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 16, color: _C.primary),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'The CMS only reports totals, not dates. Weekdays are estimated '
                    'from when you checked in, assuming classes run roughly '
                    '8:30 to 17:00, so treat them as a guide rather than a record.',
                    style: TextStyle(color: _C.sub, fontSize: 12, height: 1.45),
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

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 160,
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
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: _C.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          height: maxVal == 0
                              ? 4
                              : 4 +
                                    96 *
                                        ((pattern.hoursByWeekday[d] ?? 0) /
                                            maxVal),
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(12),
                              bottom: Radius.circular(5),
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors:
                                  maxVal > 0 &&
                                      (pattern.hoursByWeekday[d] ?? 0) == maxVal
                                  ? [_C.ink, _C.inkSoft]
                                  : [
                                      _C.primary,
                                      _C.primary.withValues(alpha: 0.45),
                                    ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _weekdayShort[d - 1],
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _C.sub,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _C.chip,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Confidence: $_confidenceText',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _C.ink,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${pattern.pinpointedHours.toStringAsFixed(0)} of '
                  '${pattern.attributedHours.toStringAsFixed(0)} absent hours '
                  'matched exactly one class day.',
                  style: const TextStyle(color: _C.sub, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared widgets
// ---------------------------------------------------------------------------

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

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _C.line),
        boxShadow: [
          BoxShadow(
            color: _C.ink.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _C.ink,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: _C.lime, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                text,
                style: const TextStyle(
                  color: _C.ink,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
