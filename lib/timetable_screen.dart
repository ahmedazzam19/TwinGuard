import 'package:flutter/material.dart';

import 'attendance_settings.dart';
import 'cms_data_store.dart';
import 'cms_webview_screen.dart' show ParsedCourseRow;
import 'course_name.dart';
import 'timetable.dart';

String _hrsText(double h) {
  if (h == h.roundToDouble()) {
    final n = h.toInt();
    return '$n hr${n == 1 ? '' : 's'}';
  }
  return '${h.toStringAsFixed(1)} hrs';
}

String _durationText(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h hr' : '$h hr $m min';
}

String _dayShort(int weekday) => kDayNames[weekday - 1].substring(0, 3);

class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key, required this.rows});

  /// The attendance rows you already fetch from the CMS.
  final List<ParsedCourseRow> rows;

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  late Future<Timetable?> _future = CmsDataStore().loadTimetable();

  Future<void> _reload() async {
    final f = CmsDataStore().loadTimetable();
    setState(() => _future = f);
    await f;
  }

  Map<String, CourseHours> get _hoursByCourse => {
    for (final r in widget.rows)
      normalizeCourseName(r.courseName): CourseHours(
        r.hoursAttended,
        r.hoursHeld,
      ),
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Schedule')),
      body: FutureBuilder<Timetable?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final t = snap.data;
          if (t == null || t.entries.isEmpty) {
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: const [
                  _InfoCard(
                    icon: Icons.calendar_month_outlined,
                    text:
                        'No timetable saved yet. Sign in again and it will '
                        'be fetched from the CMS together with your '
                        'attendance.',
                  ),
                ],
              ),
            );
          }
          return ValueListenableBuilder<int>(
            valueListenable: AttendanceSettings.threshold,
            builder: (context, threshold, _) => RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: _content(context, t, threshold),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _content(BuildContext context, Timetable t, int threshold) {
    final hours = _hoursByCourse;
    final hops = t.campusHops();
    final hopTargets = hops.map((h) => h.to).toSet();
    final titleStyle = Theme.of(context).textTheme.titleSmall;

    final out = <Widget>[
      Text(
        '${t.semester.isEmpty ? 'This semester' : t.semester} · '
        '${t.entries.length} classes · ${_hrsText(t.totalHoursPerWeek)} a week',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
      ),
      const SizedBox(height: 12),
      _todayCard(context, t),
      const SizedBox(height: 16),
      Text('If you must miss a class', style: titleStyle),
      const SizedBox(height: 8),
      _skipCard(t, hours, threshold),
    ];

    if (hops.isNotEmpty) {
      out.addAll([
        const SizedBox(height: 16),
        Text('Campus changes between classes', style: titleStyle),
        const SizedBox(height: 8),
        _hopCard(hops),
      ]);
    }

    out.add(const SizedBox(height: 16));
    for (final day in t.classDays) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 4),
          child: Text(
            '${kDayNames[day - 1]} · ${_hrsText(t.hoursOnDay(day))}',
            style: titleStyle,
          ),
        ),
      );
      for (final e in t.forDay(day)) {
        out.add(
          _ClassTile(
            entry: e,
            impact: skipImpact(
              e,
              hours[normalizeCourseName(e.course)],
              threshold,
            ),
            threshold: threshold,
            campusChangeBefore: hopTargets.contains(e),
          ),
        );
      }
      final gaps = t.freeSlots(day, minMinutes: 60);
      if (gaps.isNotEmpty) {
        out.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 4),
            child: Text(
              'Free: ${gaps.map((g) => '${formatMinute(g.startMinute)} - ${formatMinute(g.endMinute)}').join(', ')}',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ),
        );
      }
      out.add(const SizedBox(height: 8));
    }

    out.add(
      Text(
        'Based on the timetable saved at your last sign-in. Rooms and teachers '
        'can change, so sign in again to refresh. Skip costs use your current '
        'attendance hours and the required percentage chosen in the Planner.',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
      ),
    );
    return out;
  }

  Widget _todayCard(BuildContext context, Timetable t) {
    final now = DateTime.now();
    final status = t.todayStatus(now);
    final nowMin = now.hour * 60 + now.minute;

    String title;
    String? subtitle;
    IconData icon;
    final cur = status.current;
    final next = status.next;
    if (cur != null) {
      icon = Icons.school_outlined;
      title = 'In class now';
      subtitle =
          '${cur.course} until ${formatMinute(cur.endMinute)}'
          '${cur.room == null ? '' : ' · ${cur.room}'}';
    } else if (next != null) {
      icon = Icons.schedule;
      title = 'Next class in ${_durationText(next.startMinute - nowMin)}';
      subtitle =
          '${next.course} at ${formatMinute(next.startMinute)}'
          '${next.room == null ? '' : ' · ${next.room}'}';
    } else {
      final up = t.nextClassAfter(now);
      icon = Icons.nightlight_outlined;
      if (up == null) {
        title = 'No classes scheduled';
        subtitle = null;
      } else {
        title = 'No more classes today';
        final when = up.daysAhead == 1
            ? 'tomorrow'
            : kDayNames[up.entry.weekday - 1];
        subtitle =
            'Next: ${up.entry.course}, $when at '
            '${formatMinute(up.entry.startMinute)}';
      }
    }
    return _InfoCard(
      icon: icon,
      text: subtitle == null ? title : '$title\n$subtitle',
      bold: true,
    );
  }

  Widget _skipCard(Timetable t, Map<String, CourseHours> hours, int threshold) {
    if (hours.isEmpty) {
      return const _InfoCard(
        icon: Icons.info_outline,
        text: 'Attendance data is needed to work out skip costs.',
      );
    }
    final ranked = rankSkips(
      t,
      hours,
      threshold,
    ).where((s) => s.staysAboveLimit).take(3).toList();
    if (ranked.isEmpty) {
      return _InfoCard(
        icon: Icons.shield_outlined,
        text:
            'Skipping any class would take a course below $threshold%. '
            'Attend them all for now.',
      );
    }
    return Card(
      child: Column(
        children: [
          for (final s in ranked)
            ListTile(
              leading: const Icon(Icons.event_busy_outlined),
              title: Text(s.entry.course),
              subtitle: Text(
                '${_dayShort(s.entry.weekday)} ${formatMinute(s.entry.startMinute)} · '
                'costs ${_hrsText(s.entry.durationHours)} · '
                '${s.percentBefore.toStringAsFixed(1)}% to '
                '${s.percentAfter.toStringAsFixed(1)}% · could still miss '
                '${_hrsText(s.canMissHoursAfter)}',
              ),
            ),
        ],
      ),
    );
  }

  Widget _hopCard(List<CampusHop> hops) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final h in hops)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.directions_walk,
                      size: 20,
                      color: Colors.orange.shade800,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${_dayShort(h.weekday)}: ${h.from.course} (${h.from.building}) '
                        'to ${h.to.course} (${h.to.building}) · '
                        '${h.gapMinutes == 0 ? 'no time in between' : '${h.gapMinutes} min in between'}',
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

class _ClassTile extends StatelessWidget {
  const _ClassTile({
    required this.entry,
    required this.impact,
    required this.threshold,
    required this.campusChangeBefore,
  });

  final TimetableEntry entry;
  final SkipImpact impact;
  final int threshold;
  final bool campusChangeBefore;

  Color get _color {
    if (!impact.hasData) return Colors.grey.shade600;
    if (!impact.staysAboveLimit) return Colors.red.shade700;
    if (impact.canMissHoursAfter < 2) return Colors.orange.shade800;
    return Colors.green.shade700;
  }

  String get _impactText {
    if (!impact.hasData) return 'No attendance data for this course yet.';
    final base =
        'Skipping this class costs ${_hrsText(entry.durationHours)}: '
        '${impact.percentBefore.toStringAsFixed(1)}% to '
        '${impact.percentAfter.toStringAsFixed(1)}% (limit $threshold%).';
    return impact.staysAboveLimit
        ? '$base You could still miss ${_hrsText(impact.canMissHoursAfter)} '
              'afterwards.'
        : '$base That would put you below the limit.';
  }

  @override
  Widget build(BuildContext context) {
    final place = [
      entry.room,
      entry.building,
    ].where((s) => s != null && s.isNotEmpty).join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(Icons.circle, size: 12, color: _color),
        title: Text(
          entry.course,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          place.isEmpty ? entry.timeRange : '${entry.timeRange} · $place',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (entry.teacher != null)
            Text(entry.teacher!, style: TextStyle(color: Colors.grey.shade700)),
          if (campusChangeBefore) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.directions_walk,
                  size: 16,
                  color: Colors.orange.shade800,
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text('Campus change right before this class.'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(_impactText, style: TextStyle(color: _color)),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.text, this.bold = false});
  final IconData icon;
  final String text;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: bold
                    ? const TextStyle(fontWeight: FontWeight.w600)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
