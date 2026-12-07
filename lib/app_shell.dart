import 'package:flutter/material.dart';

import 'app_chrome.dart';
import 'attendance_insights_screen.dart';
import 'attendance_planner_screen.dart';
import 'attendance_settings.dart';
import 'cgpa_planner_screen.dart';
import 'cms_webview_screen.dart' show ParsedCourseRow;
import 'home_screen.dart';
import 'lms_auto_submit_screen.dart';
import 'lms_auto_submit_service.dart';
import 'timetable_screen.dart';

/// The main screen after sign-in: a floating bottom navigation bar that
/// switches between Attendance, Planner, Insights, Schedule, CGPA and Submit.
///
/// To add more screens later, add one page to [_pages] and one item to the
/// list inside AppNavBar (app_chrome.dart), in the same order. (A bottom bar
/// works best with up to five tabs.)
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.rows,
    required this.storedCount,
    required this.mode,
  });

  final List<ParsedCourseRow> rows;
  final int storedCount;
  final String mode;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  late final List<Widget> _pages = [
    HomeScreen(
      rows: widget.rows,
      storedCount: widget.storedCount,
      mode: widget.mode,
    ),
    AttendancePlannerScreen(rows: widget.rows),
    const AttendanceInsightsScreen(),
    TimetableScreen(rows: widget.rows),
    const CgpaPlannerScreen(),
    const LmsAutoSubmitScreen(),
  ];

  @override
  void initState() {
    super.initState();
    // Loads the saved "required attendance %" shared by the Planner,
    // Insights and Schedule screens.
    AttendanceSettings.load();
    // Starts the scheduler for auto-submit uploads.
    LmsAutoSubmitService.instance.start();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F4FB),
      // IndexedStack keeps each page alive, so slider positions and tab
      // choices are not lost when you switch between tabs.
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: AppNavBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
      ),
    );
  }
}