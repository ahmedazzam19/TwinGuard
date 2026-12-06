import 'package:flutter/material.dart';

import 'app_chrome.dart';
import 'attendance_settings.dart';
import 'cms_data_store.dart';
import 'cms_webview_screen.dart' show ParsedCourseRow;
import 'course_name.dart';
import 'timetable.dart';

// ---- design tokens (UI only) -------------------------------------------------
class _C {
  static const bg = Color(0xFFF5F4FB);
  static const ink = Color(0xFF14112B);
  static const inkSoft = Color(0xFF2E2470);
  static const sub = Color(0xFF6B6A85);
  static const line = Color(0xFFE2DFF2);
  static const chip = Color(0xFFEFEDFB);
  static const primary = Color(0xFF6D5EF5);
  static const lime = Color(0xFFC6F432);
  static const green = Color(0xFF0E9F6E);
  static const amber = Color(0xFFD97706);
  static const red = Color(0xFFE5484D);

  /// Each course gets a stable colour pair, so the same subject always looks
  /// the same everywhere on the screen.
  static const gradients = <List<Color>>[
    [Color(0xFF5B4BE0), Color(0xFF8B7BFF)],
    [Color(0xFF0284C7), Color(0xFF22B8E8)],
    [Color(0xFFEA580C), Color(0xFFFB923C)],
    [Color(0xFFDB2777), Color(0xFFF472B6)],
    [Color(0xFF0D9488), Color(0xFF2DD4BF)],
    [Color(0xFF7C3AED), Color(0xFFB794F6)],
    [Color(0xFFB45309), Color(0xFFF59E0B)],
  ];
}

List<Color> _gradFor(String course) {
  var h = 0;
  for (final u in course.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return _C.gradients[h % _C.gradients.length];
}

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

  Widget _title() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(4, 8, 4, 16),
      child: Text(
        'Schedule',
        style: TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w900,
          letterSpacing: -1.2,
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
          const Positioned.fill(child: AppBackdrop()),
          SafeArea(
            bottom: false,
            child: FutureBuilder<Timetable?>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(
                    child: CircularProgressIndicator(color: _C.primary),
                  );
                }
                final t = snap.data;
                if (t == null || t.entries.isEmpty) {
                  return RefreshIndicator(
                    color: _C.primary,
                    onRefresh: _reload,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                      children: [
                        _title(),
                        const _InfoCard(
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
                    color: _C.primary,
                    onRefresh: _reload,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                      children: [_title(), ..._content(context, t, threshold)],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, Timetable t, int threshold) {
    final hours = _hoursByCourse;
    final hops = t.campusHops();
    final hopTargets = hops.map((h) => h.to).toSet();

    final out = <Widget>[
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _MetaChip(
            icon: Icons.event_note_rounded,
            text: t.semester.isEmpty ? 'This semester' : t.semester,
            dark: true,
          ),
          _MetaChip(
            icon: Icons.class_rounded,
            text: '${t.entries.length} classes',
          ),
          _MetaChip(
            icon: Icons.timelapse_rounded,
            text: '${_hrsText(t.totalHoursPerWeek)} a week',
          ),
        ],
      ),
      const SizedBox(height: 16),
      _todayCard(context, t),
      const SizedBox(height: 28),
      const _SectionTitle('If you must miss a class'),
      const SizedBox(height: 12),
      _skipCard(t, hours, threshold),
    ];

    if (hops.isNotEmpty) {
      out.addAll([
        const SizedBox(height: 28),
        const _SectionTitle('Campus changes between classes'),
        const SizedBox(height: 12),
        _hopCard(hops),
      ]);
    }

    out.add(const SizedBox(height: 30));
    for (final day in t.classDays) {
      out.add(_dayHeader(t, day));
      out.add(const SizedBox(height: 14));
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
            padding: const EdgeInsets.only(left: 94, bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: _C.lime.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.free_breakfast_outlined,
                      size: 15,
                      color: _C.ink,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Free: ${gaps.map((g) => '${formatMinute(g.startMinute)} - ${formatMinute(g.endMinute)}').join(', ')}',
                        style: const TextStyle(
                          color: _C.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      out.add(const SizedBox(height: 24));
    }

    out.add(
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
                'Based on the timetable saved at your last sign-in. Rooms and teachers '
                'can change, so sign in again to refresh. Skip costs use your current '
                'attendance hours and the required percentage chosen in the Planner.',
                style: TextStyle(color: _C.sub, fontSize: 12, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    );
    return out;
  }

  Widget _dayHeader(Timetable t, int day) {
    return Row(
      children: [
        Container(
          width: 54,
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_C.ink, _C.inkSoft],
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: _C.ink.withValues(alpha: 0.25),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Text(
            _dayShort(day).toUpperCase(),
            style: const TextStyle(
              color: _C.lime,
              fontWeight: FontWeight.w900,
              fontSize: 15,
              letterSpacing: 1,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                kDayNames[day - 1],
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: _C.ink,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _hrsText(t.hoursOnDay(day)),
                style: const TextStyle(
                  color: _C.sub,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _todayCard(BuildContext context, Timetable t) {
    final now = DateTime.now();
    final status = t.todayStatus(now);
    final nowMin = now.hour * 60 + now.minute;

    String label;
    String? main;
    String? detail;
    IconData icon;
    double? progress;
    final cur = status.current;
    final next = status.next;
    if (cur != null) {
      icon = Icons.sensors_rounded;
      label = 'In class now';
      main = cur.course;
      detail =
          'until ${formatMinute(cur.endMinute)}'
          '${cur.room == null ? '' : ' · ${cur.room}'}';
      final span = cur.endMinute - cur.startMinute;
      progress = span <= 0
          ? 0.0
          : ((nowMin - cur.startMinute) / span).clamp(0.0, 1.0).toDouble();
    } else if (next != null) {
      icon = Icons.schedule_rounded;
      label = 'Next class in ${_durationText(next.startMinute - nowMin)}';
      main = next.course;
      detail =
          'at ${formatMinute(next.startMinute)}'
          '${next.room == null ? '' : ' · ${next.room}'}';
    } else {
      final up = t.nextClassAfter(now);
      icon = Icons.nightlight_round;
      if (up == null) {
        label = 'No classes scheduled';
      } else {
        label = 'No more classes today';
        final when = up.daysAhead == 1
            ? 'tomorrow'
            : kDayNames[up.entry.weekday - 1];
        main = up.entry.course;
        detail = 'Next: $when at ${formatMinute(up.entry.startMinute)}';
      }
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
            top: -50,
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _C.lime.withValues(alpha: 0.10),
              ),
            ),
          ),
          Positioned(
            right: 20,
            bottom: -60,
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.08),
                  width: 12,
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: _C.lime,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: _C.ink),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        label,
                        style: const TextStyle(
                          color: _C.ink,
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (main != null) ...[
                const SizedBox(height: 16),
                Text(
                  main,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.7,
                    height: 1.15,
                  ),
                ),
              ],
              if (detail != null) ...[
                const SizedBox(height: 6),
                Text(
                  detail,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (progress != null) ...[
                const SizedBox(height: 18),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 8,
                    color: _C.lime,
                    backgroundColor: Colors.white.withValues(alpha: 0.15),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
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
    return _Panel(
      child: Column(
        children: [
          for (var i = 0; i < ranked.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: _C.line),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _gradFor(ranked[i].entry.course),
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.event_busy_outlined,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ranked[i].entry.course,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: _C.ink,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${_dayShort(ranked[i].entry.weekday)} ${formatMinute(ranked[i].entry.startMinute)} · '
                        'costs ${_hrsText(ranked[i].entry.durationHours)} · '
                        '${ranked[i].percentBefore.toStringAsFixed(1)}% to '
                        '${ranked[i].percentAfter.toStringAsFixed(1)}% · could still miss '
                        '${_hrsText(ranked[i].canMissHoursAfter)}',
                        style: const TextStyle(
                          color: _C.sub,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _hopCard(List<CampusHop> hops) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _C.amber.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: _C.amber.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final h in hops)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: _C.amber,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.directions_walk,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '${_dayShort(h.weekday)}: ${h.from.course} (${h.from.building}) '
                        'to ${h.to.course} (${h.to.building}) · '
                        '${h.gapMinutes == 0 ? 'no time in between' : '${h.gapMinutes} min in between'}',
                        style: const TextStyle(
                          color: _C.ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          height: 1.4,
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

// ---- class tile (timeline entry) ---------------------------------------------

class _ClassTile extends StatefulWidget {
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

  @override
  State<_ClassTile> createState() => _ClassTileState();
}

class _ClassTileState extends State<_ClassTile> {
  bool _open = false;

  Color get _color {
    final impact = widget.impact;
    if (!impact.hasData) return _C.sub;
    if (!impact.staysAboveLimit) return _C.red;
    if (impact.canMissHoursAfter < 2) return _C.amber;
    return _C.green;
  }

  String get _impactText {
    final impact = widget.impact;
    final entry = widget.entry;
    if (!impact.hasData) return 'No attendance data for this course yet.';
    final base =
        'Skipping this class costs ${_hrsText(entry.durationHours)}: '
        '${impact.percentBefore.toStringAsFixed(1)}% to '
        '${impact.percentAfter.toStringAsFixed(1)}% (limit ${widget.threshold}%).';
    return impact.staysAboveLimit
        ? '$base You could still miss ${_hrsText(impact.canMissHoursAfter)} '
              'afterwards.'
        : '$base That would put you below the limit.';
  }

  Widget _pill(IconData? icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.20),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: Colors.white),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final grad = _gradFor(entry.course);
    final places = [
      entry.room,
      entry.building,
    ].where((s) => s != null && s.isNotEmpty).cast<String>().toList();

    final card = GestureDetector(
      onTap: () => setState(() => _open = !_open),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: grad,
          ),
          boxShadow: [
            BoxShadow(
              color: grad.first.withValues(alpha: 0.30),
              blurRadius: 16,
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
                  child: Text(
                    entry.course,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: _color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _pill(Icons.access_time_rounded, entry.timeRange),
                for (final p in places) _pill(Icons.place_outlined, p),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: _open
                  ? Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (entry.teacher != null)
                              Row(
                                children: [
                                  const Icon(
                                    Icons.person_outline_rounded,
                                    size: 16,
                                    color: _C.sub,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      entry.teacher!,
                                      style: const TextStyle(
                                        color: _C.ink,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            if (widget.campusChangeBefore) ...[
                              const SizedBox(height: 8),
                              const Row(
                                children: [
                                  Icon(
                                    Icons.directions_walk,
                                    size: 16,
                                    color: _C.amber,
                                  ),
                                  SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Campus change right before this class.',
                                      style: TextStyle(
                                        color: _C.ink,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 10),
                            Text(
                              _impactText,
                              style: TextStyle(
                                color: _color,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Stack(
        children: [
          // vertical timeline rail
          Padding(
            padding: const EdgeInsets.only(left: 76),
            child: Container(
              padding: const EdgeInsets.only(left: 18, bottom: 14),
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: _C.line, width: 2)),
              ),
              child: card,
            ),
          ),
          // start / end time
          Positioned(
            left: 0,
            top: 8,
            width: 66,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatMinute(entry.startMinute),
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    color: _C.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  formatMinute(entry.endMinute),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _C.sub,
                  ),
                ),
              ],
            ),
          ),
          // dot on the rail
          Positioned(
            left: 70,
            top: 14,
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: grad),
                shape: BoxShape.circle,
                border: Border.all(color: _C.bg, width: 3),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- shared UI pieces ------------------------------------------------------

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.text, this.dark = false});
  final IconData icon;
  final String text;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: dark ? _C.ink : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: dark ? _C.ink : _C.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: dark ? _C.lime : _C.primary),
          const SizedBox(width: 7),
          Text(
            text,
            style: TextStyle(
              color: dark ? Colors.white : _C.ink,
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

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
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                text,
                style: const TextStyle(
                  color: _C.ink,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
