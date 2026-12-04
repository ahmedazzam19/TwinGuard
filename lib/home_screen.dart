// HomeScreen: shows what was just fetched and whether it was saved, echoing
// the layout of your BahriHub home screenshot (image 5) -- course name,
// attendance, and a "fetched at / some data might be incomplete" style line.

import 'package:flutter/material.dart';
import 'cms_webview_screen.dart';

class HomeScreen extends StatelessWidget {
  final List<ParsedCourseRow> rows;
  final int storedCount;
  final String mode; // 'save' or 'fetch_only'

  const HomeScreen({
    super.key,
    required this.rows,
    required this.storedCount,
    required this.mode,
  });

  @override
  Widget build(BuildContext context) {
    final now = TimeOfDay.now().format(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final row in rows) _AttendanceCard(row: row),
          const SizedBox(height: 12),
          Text(
            mode == 'save'
                ? 'Fetched at $now · saved for trends ($storedCount course${storedCount == 1 ? '' : 's'})'
                : 'Fetched at $now · nothing was saved, as you chose',
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _AttendanceCard extends StatelessWidget {
  final ParsedCourseRow row;
  const _AttendanceCard({required this.row});

  @override
  Widget build(BuildContext context) {
    final percent = row.hoursHeld > 0
        ? (row.hoursAttended / row.hoursHeld * 100).round()
        : null;
    final short = percent != null && percent < 75;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.courseName,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (row.teacherName != null)
                    Text(row.teacherName!,
                        style: const TextStyle(color: Colors.grey, fontSize: 12)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${row.hoursAttended}/${row.hoursHeld} hrs'),
                if (percent != null)
                  Text(
                    '$percent%',
                    style: TextStyle(
                      color: short ? Colors.red : Colors.green,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
