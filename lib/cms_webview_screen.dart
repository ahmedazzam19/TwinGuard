import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class ParsedCourseRow {
  final String courseName;
  final String? teacherName;
  final int hoursAttended;
  final int hoursHeld;
  ParsedCourseRow({
    required this.courseName,
    required this.hoursAttended,
    required this.hoursHeld,
    this.teacherName,
  });

  Map<String, dynamic> toJson() => {
    'course_name': courseName,
    'teacher_name': teacherName,
    'hours_attended': hoursAttended,
    'hours_held': hoursHeld,
  };
}

const String kExtractAttendanceJs = r'''
(function() {
  try {
    var table = document.querySelector("table.table");
    if (!table) { return JSON.stringify({error: "attendance table not found - layout may have changed"}); }

    var headerCells = table.querySelectorAll("thead th");
    var headers = [];
    headerCells.forEach(function(th) { headers.push(th.textContent.trim().toLowerCase().replace(/\s+/g, " ")); });

    var need = {
      course: "registered course title",
      teacher: "teacher name",
      present: "present hours",
      absent: "absent hours",
      total: "total hours"
    };
    var idx = {};
    for (var key in need) {
      var i = headers.indexOf(need[key]);
      if (i === -1) { return JSON.stringify({error: "column '" + need[key] + "' not found; found " + JSON.stringify(headers)}); }
      idx[key] = i;
    }

    var bodyRows = table.querySelectorAll("tbody tr");
    if (bodyRows.length === 0) { return JSON.stringify({error: "attendance table has no data rows"}); }

    var rows = [];
    for (var r = 0; r < bodyRows.length; r++) {
      var cells = bodyRows[r].querySelectorAll("td");
      if (cells.length < headers.length) { continue; }

      // "Present Hours" cell looks like "24.0 :80%" -- take the number before the colon
      var presentRaw = cells[idx.present].textContent.trim();
      var present = parseFloat(presentRaw.split(":")[0].trim());
      var totalRaw = cells[idx.total].textContent.trim();
      var total = parseFloat(totalRaw);

      rows.push({
        course_name: cells[idx.course].textContent.trim(),
        teacher_name: cells[idx.teacher].textContent.trim(),
        hours_attended: Math.floor(present),
        hours_held: Math.ceil(total)
      });
    }
    return JSON.stringify({rows: rows});
  } catch (e) {
    return JSON.stringify({error: "unexpected page structure: " + e.toString()});
  }
})();
''';

class CmsWebViewScreen extends StatefulWidget {
  final String cmsBaseUrl; // e.g. https://cms.bahria.edu.pk
  final String loginPath; // e.g. /Sys/StudentLogin/Login.aspx
  final String
  attendancePath; // e.g. /Sys/Student/ClassAttendance/StudentWiseAttendance.aspx
  final void Function(List<ParsedCourseRow> rows) onFetched;
  final void Function(String reason) onFailed;

  const CmsWebViewScreen({
    super.key,
    required this.cmsBaseUrl,
    required this.loginPath,
    required this.attendancePath,
    required this.onFetched,
    required this.onFailed,
  });

  @override
  State<CmsWebViewScreen> createState() => _CmsWebViewScreenState();
}

class _CmsWebViewScreenState extends State<CmsWebViewScreen> {
  late final WebViewController _controller;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) {
            if (url.contains(widget.attendancePath)) {
              setState(() {});
            }
          },
        ),
      )
      ..loadRequest(Uri.parse('${widget.cmsBaseUrl}${widget.loginPath}'));
  }

  Future<void> _fetchNow() async {
    setState(() => _busy = true);
    // Navigate to the attendance page inside the SAME logged-in WebView
    // session. If the student never actually completed the real CMS login,
    // Bahria's own portal will redirect back to its own login page, and the
    // JS below will fail to find the table -- surfaced via onFailed.
    await _controller.loadRequest(
      Uri.parse('${widget.cmsBaseUrl}${widget.attendancePath}'),
    );
    await Future.delayed(
      const Duration(milliseconds: 800),
    ); // let the page render
    final raw = await _controller.runJavaScriptReturningResult(
      kExtractAttendanceJs,
    );

    // runJavaScriptReturningResult double-encodes strings on some platforms
    String jsonText = raw.toString();
    if (jsonText.startsWith('"') && jsonText.endsWith('"')) {
      jsonText = jsonDecode(jsonText) as String;
    }
    final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
    setState(() => _busy = false);

    if (decoded.containsKey('error')) {
      widget.onFailed(decoded['error'] as String);
      return;
    }
    final rows = (decoded['rows'] as List)
        .map(
          (r) => ParsedCourseRow(
            courseName: r['course_name'] as String,
            teacherName: r['teacher_name'] as String?,
            hoursAttended: r['hours_attended'] as int,
            hoursHeld: r['hours_held'] as int,
          ),
        )
        .toList();
    widget.onFetched(rows);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in to CMS')),
      body: Column(
        children: [
          Expanded(child: WebViewWidget(controller: _controller)),
          Padding(
            padding: const EdgeInsets.all(12),
            child: ElevatedButton(
              onPressed: _busy ? null : _fetchNow,
              child: Text(_busy ? 'Reading attendance...' : 'Fetch now'),
            ),
          ),
        ],
      ),
    );
  }
}
