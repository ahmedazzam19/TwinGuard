import 'package:flutter/material.dart';

import 'attendance_insights_screen.dart';
import 'attendance_planner_screen.dart';
import 'attendance_settings.dart';
import 'cgpa_planner_screen.dart';
import 'cms_webview_screen.dart' show ParsedCourseRow;
import 'home_screen.dart';
import 'timetable_screen.dart';

/// The main screen after sign-in: a bottom navigation bar that switches
/// between Attendance, Planner, Insights, Schedule and CGPA.
///
/// To add more screens later, add one page to [_pages] and one
/// NavigationDestination below, in the same order. (A bottom bar works best
/// with up to five tabs.)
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
  ];

  @override
  void initState() {
    super.initState();
    // Loads the saved "required attendance %" shared by the Planner,
    // Insights and Schedule screens.
    AttendanceSettings.load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack keeps each page alive, so slider positions and tab
      // choices are not lost when you switch between tabs.
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: 'Attendance',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_available_outlined),
            selectedIcon: Icon(Icons.event_available),
            label: 'Planner',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Insights',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Schedule',
          ),
          NavigationDestination(
            icon: Icon(Icons.school_outlined),
            selectedIcon: Icon(Icons.school),
            label: 'CGPA',
          ),
        ],
      ),
    );
  }
}
