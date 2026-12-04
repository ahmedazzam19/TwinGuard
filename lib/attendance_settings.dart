import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The required-attendance percentage shared by the Planner and the Insights
/// screens. Changing it in one place updates the other immediately, and it is
/// remembered between app launches.
class AttendanceSettings {
  AttendanceSettings._();

  /// Conservative default: if the real rule is looser you only get an early
  /// warning; a default that is too loose could cost you an exam.
  static const int defaultThreshold = 80;

  static const String _key = 'attendance_threshold_v1';

  static final ValueNotifier<int> threshold = ValueNotifier<int>(
    defaultThreshold,
  );

  /// Call once at startup.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getInt(_key);
      if (v != null && v > 0 && v < 100) threshold.value = v;
    } catch (e) {
      debugPrint('AttendanceSettings.load failed: $e');
    }
  }

  static Future<void> set(int value) async {
    threshold.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_key, value);
    } catch (e) {
      debugPrint('AttendanceSettings.set failed: $e');
    }
  }
}
