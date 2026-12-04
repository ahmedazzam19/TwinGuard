import 'dart:convert';

import 'attendance_engine.dart';
import 'course_name.dart';

/// Timetable model and schedule engine.
///
/// Pure Dart (no Flutter, no storage) so it is easy to unit test.
///
/// The CMS stores the timetable as JSON inside a hidden field
/// (`BodyPH_hfCalendarJson`). Every event has a weekday (1 = Monday), and a
/// `timeSlot` string with one character per fixed-length slot of the day
/// ('1' = class in that slot). With 96 slots a slot is 15 minutes.

const List<String> kDayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// "10:00 AM" style label for a minute of the day (0 to 1439).
String formatMinute(int minuteOfDay) {
  final h24 = minuteOfDay ~/ 60;
  final mm = (minuteOfDay % 60).toString().padLeft(2, '0');
  final h = h24 % 12 == 0 ? 12 : h24 % 12;
  return '$h:$mm ${h24 < 12 ? 'AM' : 'PM'}';
}

class TimetableEntry {
  const TimetableEntry({
    required this.weekday,
    required this.startMinute,
    required this.endMinute,
    required this.course,
    this.teacher,
    this.room,
    this.building,
  });

  /// 1 = Monday ... 7 = Sunday (same as DateTime.weekday).
  final int weekday;
  final int startMinute;
  final int endMinute;
  final String course;
  final String? teacher;
  final String? room;
  final String? building;

  int get durationMinutes => endMinute - startMinute;
  double get durationHours => durationMinutes / 60;
  String get timeRange =>
      '${formatMinute(startMinute)} - ${formatMinute(endMinute)}';
}

class CourseLoad {
  const CourseLoad({
    required this.course,
    required this.hoursPerWeek,
    required this.weekdays,
  });
  final String course;
  final double hoursPerWeek;
  final List<int> weekdays;
}

/// Two classes in different buildings with little or no time in between.
class CampusHop {
  const CampusHop({
    required this.from,
    required this.to,
    required this.gapMinutes,
  });
  final TimetableEntry from;
  final TimetableEntry to;
  final int gapMinutes;
  int get weekday => from.weekday;
}

class FreeSlot {
  const FreeSlot(this.startMinute, this.endMinute);
  final int startMinute;
  final int endMinute;
  int get minutes => endMinute - startMinute;
}

class UpcomingClass {
  const UpcomingClass(this.entry, this.daysAhead);
  final TimetableEntry entry;

  /// 0 = later today, 1 = tomorrow, ... 7 = same weekday next week.
  final int daysAhead;
}

class TodayStatus {
  const TodayStatus({this.current, this.next, required this.today});
  final TimetableEntry? current;
  final TimetableEntry? next;
  final List<TimetableEntry> today;
}

/// Attended and held hours for one course (from the attendance page).
class CourseHours {
  const CourseHours(this.attended, this.held);
  final int attended;
  final int held;
}

class SkipImpact {
  const SkipImpact({
    required this.entry,
    required this.hasData,
    this.percentBefore = 0,
    this.percentAfter = 0,
    this.canMissHoursAfter = 0,
    this.staysAboveLimit = true,
  });

  final TimetableEntry entry;
  final bool hasData;
  final double percentBefore;
  final double percentAfter;

  /// Hours you could still miss in this course after skipping this class.
  final double canMissHoursAfter;
  final bool staysAboveLimit;

  /// Percentage points lost by skipping this one class.
  double get dropPoints => percentBefore - percentAfter;
}

/// What happens to a course's attendance if you skip [entry] once.
///
/// Lectures can be 1.5 hours, so the maths runs in half-hour units (whole
/// numbers) to stay exact: an hour counts as 2 units.
SkipImpact skipImpact(TimetableEntry entry, CourseHours? hours, int threshold) {
  if (hours == null || hours.held <= 0) {
    return SkipImpact(entry: entry, hasData: false);
  }
  final units = (entry.durationMinutes / 30).ceil();
  final before = AttendanceAdvice(
    attended: hours.attended * 2,
    held: hours.held * 2,
    threshold: threshold,
  );
  final after = AttendanceAdvice(
    attended: hours.attended * 2,
    held: hours.held * 2 + units,
    threshold: threshold,
  );
  return SkipImpact(
    entry: entry,
    hasData: true,
    percentBefore: before.percent,
    percentAfter: after.percent,
    canMissHoursAfter: after.canMiss / 2,
    staysAboveLimit: !after.isBelowThreshold,
  );
}

class Timetable {
  const Timetable({required this.semester, required this.entries});

  final String semester;
  final List<TimetableEntry> entries;

  /// Parses the JSON found in the CMS hidden field `hfCalendarJson`.
  factory Timetable.fromCalendarJson(String jsonText) {
    final j = jsonDecode(jsonText) as Map<String, dynamic>;
    final events = (j['eventsData'] as List?) ?? const [];
    final entries = <TimetableEntry>[];

    for (final raw in events) {
      final e = raw as Map<String, dynamic>;
      final data =
          (e['data'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{};
      final range =
          _slotRange(e['timeSlot'] as String?) ??
          _parseTiming(e['timing'] as String?);
      if (range == null) continue;

      final title = (data['courseTitle'] as String?)?.trim();
      if (title == null || title.isEmpty) continue;

      String? clean(dynamic v) {
        final s = (v as String?)?.trim();
        return (s == null || s.isEmpty) ? null : s;
      }

      entries.add(
        TimetableEntry(
          weekday: (e['weekDay'] as num).toInt(),
          startMinute: range[0],
          endMinute: range[1],
          course: title,
          teacher: clean(data['facultyMemberName']),
          room: clean(data['roomName']),
          building: clean(data['buildingAlias']),
        ),
      );
    }

    entries.sort((a, b) {
      final byDay = a.weekday.compareTo(b.weekday);
      return byDay != 0 ? byDay : a.startMinute.compareTo(b.startMinute);
    });
    return Timetable(
      semester: (j['semester'] as String?)?.trim() ?? '',
      entries: entries,
    );
  }

  // ---- basic views ---------------------------------------------------------

  List<TimetableEntry> forDay(int weekday) {
    final list = entries.where((e) => e.weekday == weekday).toList();
    list.sort((a, b) => a.startMinute.compareTo(b.startMinute));
    return list;
  }

  /// Weekdays (1 to 7) that have at least one class, in order.
  List<int> get classDays {
    final days = {for (final e in entries) e.weekday}.toList();
    days.sort();
    return days;
  }

  double hoursOnDay(int weekday) =>
      forDay(weekday).fold<double>(0, (s, e) => s + e.durationHours);

  double get totalHoursPerWeek =>
      entries.fold<double>(0, (s, e) => s + e.durationHours);

  /// Which weekdays each course meets. Keys are normalised course names
  /// (see [normalizeCourseName]); used to make absence weekdays exact.
  Map<String, Set<int>> courseDays() {
    final out = <String, Set<int>>{};
    for (final e in entries) {
      out
          .putIfAbsent(normalizeCourseName(e.course), () => <int>{})
          .add(e.weekday);
    }
    return out;
  }

  List<CourseLoad> weeklyLoad() {
    final hours = <String, double>{};
    final days = <String, Set<int>>{};
    final names = <String, String>{};
    for (final e in entries) {
      final key = normalizeCourseName(e.course);
      names.putIfAbsent(key, () => e.course);
      hours[key] = (hours[key] ?? 0) + e.durationHours;
      days.putIfAbsent(key, () => <int>{}).add(e.weekday);
    }
    final out = [
      for (final k in hours.keys)
        CourseLoad(
          course: names[k]!,
          hoursPerWeek: hours[k]!,
          weekdays: (days[k]!.toList()..sort()),
        ),
    ];
    out.sort((a, b) => b.hoursPerWeek.compareTo(a.hoursPerWeek));
    return out;
  }

  // ---- campus changes ------------------------------------------------------

  /// Consecutive classes in different buildings with at most [maxGapMinutes]
  /// between them.
  List<CampusHop> campusHops({int maxGapMinutes = 30}) {
    final out = <CampusHop>[];
    for (final d in classDays) {
      final list = forDay(d);
      for (var i = 1; i < list.length; i++) {
        final a = list[i - 1];
        final b = list[i];
        final ba = a.building;
        final bb = b.building;
        if (ba == null || bb == null) continue;
        final gap = b.startMinute - a.endMinute;
        if (ba != bb && gap <= maxGapMinutes) {
          out.add(CampusHop(from: a, to: b, gapMinutes: gap < 0 ? 0 : gap));
        }
      }
    }
    return out;
  }

  // ---- free time -----------------------------------------------------------

  /// Free gaps between [dayStartMinute] and [dayEndMinute] (default 8:30 to 17:00).
  List<FreeSlot> freeSlots(
    int weekday, {
    int dayStartMinute = 510,
    int dayEndMinute = 1020,
    int minMinutes = 30,
  }) {
    final out = <FreeSlot>[];
    var cursor = dayStartMinute;
    for (final e in forDay(weekday)) {
      if (e.startMinute - cursor >= minMinutes) {
        out.add(FreeSlot(cursor, e.startMinute));
      }
      if (e.endMinute > cursor) cursor = e.endMinute;
    }
    if (dayEndMinute - cursor >= minMinutes) {
      out.add(FreeSlot(cursor, dayEndMinute));
    }
    return out;
  }

  // ---- now -----------------------------------------------------------------

  TodayStatus todayStatus(DateTime now) {
    final nowMin = now.hour * 60 + now.minute;
    final today = forDay(now.weekday);
    TimetableEntry? current;
    TimetableEntry? next;
    for (final e in today) {
      if (e.startMinute <= nowMin && nowMin < e.endMinute) {
        current ??= e;
      } else if (e.startMinute > nowMin) {
        next ??= e;
      }
    }
    return TodayStatus(current: current, next: next, today: today);
  }

  /// The next class that has not started yet (later today, or on the
  /// following days).
  UpcomingClass? nextClassAfter(DateTime now) {
    final nowMin = now.hour * 60 + now.minute;
    for (var offset = 0; offset <= 7; offset++) {
      final day = ((now.weekday - 1 + offset) % 7) + 1;
      for (final e in forDay(day)) {
        if (offset > 0 || e.startMinute > nowMin) {
          return UpcomingClass(e, offset);
        }
      }
    }
    return null;
  }
}

/// Every class with its skip impact, safest skips first (smallest drop in
/// attendance), then classes that would push the course under the limit.
List<SkipImpact> rankSkips(
  Timetable t,
  Map<String, CourseHours> hoursByCourse,
  int threshold,
) {
  final list = <SkipImpact>[];
  for (final e in t.entries) {
    final impact = skipImpact(
      e,
      hoursByCourse[normalizeCourseName(e.course)],
      threshold,
    );
    if (impact.hasData) list.add(impact);
  }
  list.sort((a, b) {
    if (a.staysAboveLimit != b.staysAboveLimit) {
      return a.staysAboveLimit ? -1 : 1;
    }
    final byDrop = a.dropPoints.compareTo(b.dropPoints);
    if (byDrop != 0) return byDrop;
    return b.canMissHoursAfter.compareTo(a.canMissHoursAfter);
  });
  return list;
}

// ---------------------------------------------------------------------------
// Parsing helpers
// ---------------------------------------------------------------------------

/// [startMinute, endMinute] from a slot string such as '000011110000...'.
List<int>? _slotRange(String? slots) {
  if (slots == null || slots.isEmpty) return null;
  final first = slots.indexOf('1');
  if (first < 0) return null;
  final last = slots.lastIndexOf('1');
  final perSlot = 1440 ~/ slots.length;
  return [first * perSlot, (last + 1) * perSlot];
}

/// Fallback: parses text like '10:00 AM - 11:30 AM'.
List<int>? _parseTiming(String? timing) {
  if (timing == null) return null;
  final m = RegExp(
    r'(\d{1,2}):(\d{2})\s*([AP]M)\s*-\s*(\d{1,2}):(\d{2})\s*([AP]M)',
    caseSensitive: false,
  ).firstMatch(timing);
  if (m == null) return null;
  int toMinutes(String h, String min, String ap) {
    var hour = int.parse(h) % 12;
    if (ap.toUpperCase() == 'PM') hour += 12;
    return hour * 60 + int.parse(min);
  }

  return [
    toMinutes(m.group(1)!, m.group(2)!, m.group(3)!),
    toMinutes(m.group(4)!, m.group(5)!, m.group(6)!),
  ];
}
