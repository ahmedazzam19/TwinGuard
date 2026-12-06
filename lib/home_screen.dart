// HomeScreen: shows what was just fetched and whether it was saved, echoing
// the layout of your BahriHub home screenshot (image 5) -- course name,
// attendance, and a "fetched at / some data might be incomplete" style line.

import 'package:flutter/material.dart';

import 'app_chrome.dart';
import 'cms_webview_screen.dart';

// ---- design tokens (UI only) -------------------------------------------------
class _C {
  static const bg = Color(0xFFF5F4FB);
  static const ink = Color(0xFF14112B);
  static const inkSoft = Color(0xFF2E2470);
  static const sub = Color(0xFF6B6A85);
  static const line = Color(0xFFE8E6F4);
  static const lime = Color(0xFFC6F432);
  static const green = Color(0xFF0E9F6E);
  static const red = Color(0xFFE5484D);
  static const hues = <Color>[
    Color(0xFF6D5EF5),
    Color(0xFF0EA5E9),
    Color(0xFFF97316),
    Color(0xFFEC4899),
    Color(0xFF14B8A6),
    Color(0xFF8B5CF6),
    Color(0xFFEAB308),
  ];
}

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
    final saved = mode == 'save';
    final statusText = saved
        ? 'Fetched at $now · saved for trends ($storedCount course${storedCount == 1 ? '' : 's'})'
        : 'Fetched at $now · nothing was saved, as you chose';

    return Scaffold(
      backgroundColor: _C.bg,
      body: Stack(
        children: [
          // soft decorative glow behind the content
          const Positioned.fill(child: AppBackdrop()),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              children: [
                _hero(statusText, saved),
                const SizedBox(height: 18),
                for (var i = 0; i < rows.length; i++)
                  _AttendanceCard(
                    row: rows[i],
                    hue: _C.hues[i % _C.hues.length],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _hero(String statusText, bool saved) {
    return Container(
      padding: const EdgeInsets.all(20),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_C.ink, _C.inkSoft],
        ),
        boxShadow: [
          BoxShadow(
            color: _C.ink.withOpacity(0.30),
            blurRadius: 26,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: -40,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _C.lime.withOpacity(0.10),
              ),
            ),
          ),
          Positioned(
            right: 30,
            bottom: -50,
            child: Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withOpacity(0.10),
                  width: 10,
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: _C.lime,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.fact_check_rounded,
                      size: 20,
                      color: _C.ink,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${rows.length} COURSE${rows.length == 1 ? '' : 'S'}',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.7),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.6,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Attendance',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      saved
                          ? Icons.cloud_done_rounded
                          : Icons.visibility_rounded,
                      size: 16,
                      color: _C.lime,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        statusText,
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.88),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AttendanceCard extends StatelessWidget {
  final ParsedCourseRow row;
  final Color hue;
  const _AttendanceCard({required this.row, required this.hue});

  String get _initials {
    final words = row.courseName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    return words.take(2).map((w) => w[0]).join().toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final percent = row.hoursHeld > 0
        ? (row.hoursAttended / row.hoursHeld * 100).round()
        : null;
    final short = percent != null && percent < 75;
    final Color status = percent == null
        ? _C.sub
        : short
        ? _C.red
        : _C.green;
    final String statusLabel = percent == null
        ? 'No classes yet'
        : short
        ? 'Below 75%'
        : 'On track';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: _C.line),
        boxShadow: [
          BoxShadow(
            color: _C.ink.withOpacity(0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [hue, hue.withOpacity(0.65)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  _initials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.courseName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: _C.ink,
                        letterSpacing: -0.2,
                        height: 1.25,
                      ),
                    ),
                    if (row.teacherName != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        row.teacherName!,
                        style: const TextStyle(
                          color: _C.sub,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                percent != null ? '$percent%' : '--',
                style: TextStyle(
                  color: status,
                  fontWeight: FontWeight.w900,
                  fontSize: 26,
                  letterSpacing: -1,
                  height: 1.0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // progress bar with a tick at the 75% line
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final frac = percent == null
                  ? 0.0
                  : (percent / 100).clamp(0.0, 1.0).toDouble();
              return SizedBox(
                height: 10,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: status.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    Container(
                      width: w * frac,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [status.withOpacity(0.7), status],
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    Positioned(
                      left: w * 0.75 - 1,
                      top: -3,
                      bottom: -3,
                      child: Container(
                        width: 2,
                        decoration: BoxDecoration(
                          color: _C.ink.withOpacity(0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.schedule_rounded, size: 15, color: _C.sub),
              const SizedBox(width: 5),
              Text(
                '${row.hoursAttended}/${row.hoursHeld} hrs',
                style: const TextStyle(
                  color: _C.ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: status.withOpacity(0.11),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: status,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        color: status,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
