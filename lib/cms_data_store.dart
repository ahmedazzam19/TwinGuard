import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'academic_record.dart';
import 'timetable.dart';

/// Keeps the latest timetable and academic record ON THE PHONE.
/// Nothing here is sent anywhere. Both are refreshed at every sign-in.
class CmsDataStore {
  static const String _timetableKey = 'timetable_json_v1';
  static const String _recordKey = 'academic_record_json_v1';
  static const String _fetchedAtKey = 'extras_fetched_at_v1';

  /// Saves whatever the last sign-in returned. Each item is checked first, and
  /// a missing or broken one never overwrites good data from an earlier
  /// sign-in. Never throws.
  Future<void> saveExtras({String? timetableJson, String? resultsJson}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await _saveValidated(
        prefs,
        _timetableKey,
        timetableJson,
        (raw) => Timetable.fromCalendarJson(raw),
      );
      await _saveValidated(
        prefs,
        _recordKey,
        resultsJson,
        (raw) => AcademicRecord.fromJson(raw),
      );
    } catch (e) {
      debugPrint('CmsDataStore.saveExtras failed: $e');
    }
  }

  Future<void> _saveValidated(
    SharedPreferences prefs,
    String key,
    String? raw,
    void Function(String raw) validate,
  ) async {
    if (raw == null || raw.isEmpty) return;
    try {
      validate(raw);
      await prefs.setString(key, raw);
      await prefs.setString(_fetchedAtKey, DateTime.now().toIso8601String());
    } catch (e) {
      debugPrint('CmsDataStore: ignoring invalid data for $key: $e');
    }
  }

  Future<Timetable?> loadTimetable() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_timetableKey);
      if (raw == null || raw.isEmpty) return null;
      return Timetable.fromCalendarJson(raw);
    } catch (e) {
      debugPrint('CmsDataStore.loadTimetable failed: $e');
      return null;
    }
  }

  Future<AcademicRecord?> loadRecord() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_recordKey);
      if (raw == null || raw.isEmpty) return null;
      return AcademicRecord.fromJson(raw);
    } catch (e) {
      debugPrint('CmsDataStore.loadRecord failed: $e');
      return null;
    }
  }

  /// For a "log out and delete my data" button.
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_timetableKey);
    await prefs.remove(_recordKey);
    await prefs.remove(_fetchedAtKey);
  }
}
