import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'attendance_history.dart';
import 'cms_webview_screen.dart' show ParsedCourseRow;

/// Keeps a history of your attendance snapshots ON THE PHONE.
/// Nothing here is sent anywhere. Each successful CMS fetch adds one entry.
class SnapshotStore {
  static const String _key = 'attendance_snapshots_v1';
  static const int _maxSnapshots = 200;

  Future<List<AttendanceSnapshot>> loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return [];
      final list = (jsonDecode(raw) as List)
          .map((e) => AttendanceSnapshot.fromJson(e as Map<String, dynamic>))
          .toList();
      list.sort((a, b) => a.takenAt.compareTo(b.takenAt));
      return list;
    } catch (e) {
      debugPrint('SnapshotStore.loadAll failed: $e');
      return [];
    }
  }

  /// Saves the rows you just fetched from the CMS.
  ///
  /// If nothing changed since the last snapshot, the last snapshot's time is
  /// simply moved forward ("still the same as of now"). That keeps the history
  /// small and keeps the time windows used for weekday estimates accurate.
  /// Never throws: a storage problem must not break your login flow.
  Future<void> record(List<ParsedCourseRow> rows, {DateTime? now}) async {
    try {
      final snaps = await loadAll();
      final snap = AttendanceSnapshot(
        takenAt: now ?? DateTime.now(),
        courses: rows
            .map(
              (r) => CourseSnapshot(
                name: r.courseName,
                teacher: r.teacherName,
                attended: r.hoursAttended,
                held: r.hoursHeld,
              ),
            )
            .toList(),
      );

      if (snaps.isNotEmpty && snaps.last.sameCoursesAs(snap)) {
        snaps[snaps.length - 1] = snap;
      } else {
        snaps.add(snap);
      }

      final trimmed = snaps.length > _maxSnapshots
          ? snaps.sublist(snaps.length - _maxSnapshots)
          : snaps;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode(trimmed.map((s) => s.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('SnapshotStore.record failed: $e');
    }
  }

  /// For a "log out and delete my data" button.
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
