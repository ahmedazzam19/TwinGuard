import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'cms_webview_screen.dart' show ParsedCourseRow;

/// Pages fetched after login, in the same invisible session.
const String kBahriaTimetablePath =
    '/Sys/Student/CourseRegistration/TimeTable.aspx';
const String kBahriaResultPath = '/Sys/Student/Exams/ExamResult.aspx';

/// Login page for executives (the Executive tile on the CMS front page).
const String kBahriaExecutiveLoginPath = '/Logins/Executive/Login.aspx';

/// Which kind of CMS account is signing in.
enum CmsRole { student, executive }

enum CmsFetchStatus {
  success,
  badCredentials,
  formNotFound,
  extractFailed,
  timeout,
}

class CmsFetchResult {
  final CmsFetchStatus status;
  final List<ParsedCourseRow> rows;

  /// Raw JSON of the timetable (the CMS hidden field `hfCalendarJson`), or
  /// null if that page could not be read. Parsed by `Timetable.fromCalendarJson`.
  final String? timetableJson;

  /// JSON produced by the results-page extractor, or null if that page could
  /// not be read. Parsed by `AcademicRecord.fromJson`.
  final String? resultsJson;

  /// Executive sign-in only: the page the CMS sent you to after login.
  final String? landingPath;
  final String? landingTitle;

  /// Safe to show to the user.
  final String message;

  /// Console / debug screen only. May contain page text, so never show or
  /// log it in a release build.
  final String debugInfo;

  const CmsFetchResult(
    this.status, {
    this.rows = const [],
    this.timetableJson,
    this.resultsJson,
    this.landingPath,
    this.landingTitle,
    this.message = '',
    this.debugInfo = '',
  });

  bool get ok => status == CmsFetchStatus.success;
}

class _Step {
  const _Step(this.name, this.path);
  final String name;
  final String path;
  String get pathLc => path.toLowerCase();
}

class _Extracted {
  const _Extracted({this.text, this.error});
  final String? text;
  final String? error;
}

/// Logs in on the real CMS login page, then reads the attendance page, the
/// timetable and the provisional result, all inside one INVISIBLE WebView
/// (no widget, so nothing can overlap your own UI).
///
/// The attendance page is required. The timetable and result pages are
/// best-effort: if one of them cannot be read, you still get the attendance.
class CmsHeadlessClient {
  CmsHeadlessClient({
    required this.cmsBaseUrl,
    required this.loginPath,
    required this.attendancePath,
    this.timetablePath = kBahriaTimetablePath,
    this.resultPath = kBahriaResultPath,
    this.executiveLoginPath = kBahriaExecutiveLoginPath,
  });

  final String cmsBaseUrl;
  final String loginPath; // /Logins/Student/Login.aspx
  final String
  attendancePath; // /Sys/Student/ClassAttendance/StudentWiseAttendance.aspx

  /// Set either of these to null to skip that page.
  final String? timetablePath;
  final String? resultPath;

  /// Login page used when signing in as an executive.
  final String executiveLoginPath;

  // Built from the real login page HTML:
  //   input  ctl00$BodyPH$tbEnrollment   (id BodyPH_tbEnrollment)
  //   input  ctl00$BodyPH$tbPassword     (id BodyPH_tbPassword)
  //   select ctl00$BodyPH$ddlInstituteID (option values 1, 2, 3, 9, ...)
  //   select ctl00$BodyPH$ddlSubUserType (None = Student)
  //   a#BodyPH_btnLogin  (onclick=ButtonClick, href=javascript:WebForm_DoPostBackWithOptions...)
  //   input  ctl00$hfJsEnabled (starts at 0)
  // None of these controls has an inline onchange/AutoPostBack, so firing
  // 'input' and 'change' events is safe and mimics a real user.
  //
  // `user`, `pass`, `campus`, `role` arrive via callAsyncJavaScript arguments,
  // so special characters in the password cannot break the script.
  static const String _fillJs = r'''
    const PW = 'input[name$="tbPassword"], input[type=password]';
    let pw = null;
    for (let i = 0; i < 27 && !pw; i++) {
      pw = document.querySelector(PW);
      if (!pw) await new Promise(r => setTimeout(r, 300));
    }
    if (!pw) return 'no-password-field';

    const root = pw.form || document;
    const textTypes = ['text', 'tel', 'email', 'number', ''];
    const userEl = root.querySelector('input[name$="tbEnrollment"]') ||
      Array.from(root.querySelectorAll('input')).find(i =>
        textTypes.includes((i.getAttribute('type') || '').toLowerCase()) && !i.disabled);
    if (!userEl) return 'no-username-field';

    const fire = (el, names) =>
      names.forEach(n => el.dispatchEvent(new Event(n, { bubbles: true })));
    const setVal = (el, v) => {
      const desc = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), 'value');
      if (desc && desc.set) desc.set.call(el, v); else el.value = v;
      fire(el, ['input', 'change']);
    };
    setVal(userEl, user);
    setVal(pw, pass);

    // Campus (institute): match the option VALUE first, then its text.
    const sel = root.querySelector('select[name$="ddlInstituteID"]') ||
      root.querySelector('select');
    if (sel && campus) {
      const want = campus.toLowerCase();
      const opt =
        Array.from(sel.options).find(o => o.value.toLowerCase() === want) ||
        Array.from(sel.options).find(o => o.text.toLowerCase().includes(want));
      if (!opt) {
        return 'campus-not-found. Options are: ' +
          Array.from(sel.options).map(o => o.value + '=' + o.text.trim()).join(' | ');
      }
      sel.value = opt.value;
      fire(sel, ['change']);
    }

    // Role (None = Student).
    const roleSel = root.querySelector('select[name$="ddlSubUserType"]');
    if (roleSel && role) {
      const ro = Array.from(roleSel.options).find(o => o.value === role);
      if (ro) { roleSel.value = ro.value; fire(roleSel, ['change']); }
    }

    // The page starts this flag at 0 and a real browser ends up sending 1.
    const jsFlag = document.getElementById('hfJsEnabled');
    if (jsFlag && jsFlag.value === '0') jsFlag.value = '1';

    const buttons = Array.from(root.querySelectorAll(
      'input[type=submit], input[type=button], input[type=image], button, a.btn, a[id$="btnLogin"]'));
    const btn = document.getElementById('BodyPH_btnLogin') ||
      buttons.find(b => /log\s*in|sign\s*in|submit/i.test(b.value || b.textContent || '')) ||
      root.querySelector('input[type=submit], button[type=submit]');
    if (!btn) return 'no-submit-button';

    // Run the page's own client-side validation first, so a silent
    // validation failure is reported instead of looking like a hang.
    if (typeof Page_ClientValidate === 'function' && !Page_ClientValidate(btn.getAttribute('data-validationgroup') || 'Login')) {
      const msgs = Array.from(document.querySelectorAll('.text-danger'))
        .filter(e => e.offsetParent !== null && e.textContent.trim())
        .map(e => e.textContent.trim());
      return 'validation-failed: ' + msgs.join(' | ');
    }

    // Marker that lives and dies with THIS document. If it is still there
    // later, the page did not really navigate (a stray load event).
    window.__cmsTwinSubmitted = true;
    btn.click();
    return 'submitted';
  ''';

  static const String _stateJs =
      r'''JSON.stringify({pw: !!document.querySelector('input[type=password]'), marker: window.__cmsTwinSubmitted === true})''';

  static const String _diagJs = r'''
(function () {
  try {
    var e = document.getElementById('BodyPH_tbEnrollment');
    var alerts = Array.prototype.slice.call(
        document.querySelectorAll('#pageAlerts_up, .alert, .text-danger'))
      .map(function (n) { return n.offsetParent !== null ? (n.innerText || '').trim() : ''; })
      .filter(function (t) { return t; }).join(' / ').slice(0, 200);
    return JSON.stringify({
      sameDoc: window.__cmsTwinSubmitted === true,
      enrollmentLen: e ? e.value.length : -1,
      alerts: alerts,
      body: ((document.body && document.body.innerText) || '').replace(/\s+/g, ' ').slice(0, 120)
    });
  } catch (err) { return 'diag-error: ' + err; }
})();
''';

  static const String _extractJs = r'''
(function() {
  try {
    var table = document.querySelector("table.table");
    if (!table) { return JSON.stringify({error: "attendance table not found - layout may have changed"}); }
    var headerCells = table.querySelectorAll("thead th");
    var headers = [];
    headerCells.forEach(function(th) { headers.push(th.textContent.trim().toLowerCase().replace(/\s+/g, " ")); });
    var need = {
      course: "registered course title", teacher: "teacher name",
      present: "present hours", total: "total hours"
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
      if (cells.length < headers.length) continue;
      var present = parseFloat(cells[idx.present].textContent.split(":")[0].trim());
      var total = parseFloat(cells[idx.total].textContent.trim());
      if (isNaN(present) || isNaN(total)) continue;
      rows.push({
        course_name: cells[idx.course].textContent.trim(),
        teacher_name: cells[idx.teacher].textContent.trim(),
        hours_attended: Math.floor(present),
        hours_held: Math.ceil(total)
      });
    }
    return JSON.stringify({rows: rows});
  } catch (e) { return JSON.stringify({error: "unexpected page structure: " + e.toString()}); }
})();
''';

  // The timetable is not an HTML table: the page keeps it as JSON inside a
  // hidden input and draws the calendar from it with JavaScript.
  static const String _extractTimetableJs = r'''
(function() {
  try {
    var el = document.getElementById('BodyPH_hfCalendarJson') ||
      document.querySelector('input[name$="hfCalendarJson"]');
    if (!el || !el.value) { return JSON.stringify({error: "timetable data not found - layout may have changed"}); }
    return JSON.stringify({json: el.value});
  } catch (e) { return JSON.stringify({error: "unexpected page structure: " + e.toString()}); }
})();
''';

  // One table per semester (class table-hover, caption = semester name). The
  // footer row has a single cell with the GPA and CGPA; the Student
  // Information table is not table-hover, so it is skipped.
  static const String _extractResultsJs = r'''
(function() {
  try {
    var tables = document.querySelectorAll("table.table-hover");
    var semesters = [];
    tables.forEach(function(t) {
      var cap = t.querySelector("caption");
      if (!cap) { return; }
      var courses = [];
      t.querySelectorAll("tbody tr").forEach(function(tr) {
        var td = tr.querySelectorAll("td");
        if (td.length < 8) { return; }
        var c = Array.prototype.map.call(td, function(x) { return x.textContent.trim(); });
        courses.push({code: c[1], title: c[2], credits: c[4], grade: c[5], points: c[6]});
      });
      var gpa = null, cgpa = null;
      var foot = t.querySelector("td[colspan]");
      if (foot) {
        var m = foot.textContent.replace(/\s+/g, " ").match(/GPA:\s*([\d.]+).*?CGPA:\s*([\d.]+)/);
        if (m) { gpa = m[1]; cgpa = m[2]; }
      }
      semesters.push({name: cap.textContent.trim(), courses: courses, gpa: gpa, cgpa: cgpa});
    });
    if (semesters.length === 0) { return JSON.stringify({error: "no result tables found - layout may have changed"}); }
    return JSON.stringify({semesters: semesters});
  } catch (e) { return JSON.stringify({error: "unexpected page structure: " + e.toString()}); }
})();
''';

  Future<CmsFetchResult> fetchAttendance({
    required String enrollment,
    required String password,
    String? campus, // the <option value>, e.g. '1' for Islamabad E-8
    String role = 'None',
    CmsRole account = CmsRole.student,
  }) async {
    final done = Completer<CmsFetchResult>();
    final trace =
        <String>[]; // every page the invisible WebView finished loading
    final notes = <String>[]; // problems with the optional pages
    var fillInFlight = false;
    var fillAttempts = 0;
    var clicked = false;

    // Executives have no attendance, timetable or results pages: for them
    // the sign-in itself is the whole job.
    final isExecutive = account == CmsRole.executive;
    final entryPath = isExecutive ? executiveLoginPath : loginPath;

    // Pages to read after login, in order. The first one is required.
    final steps = isExecutive
        ? <_Step>[]
        : <_Step>[
            _Step('attendance', attendancePath),
            if (timetablePath != null) _Step('timetable', timetablePath!),
            if (resultPath != null) _Step('results', resultPath!),
          ];
    var stepIndex = -1; // -1 = not logged in yet
    var stepBusy = false;
    List<ParsedCourseRow>? attendanceRows;
    String? timetableJson;
    String? resultsJson;
    String? landingPath;
    String? landingTitle;

    void finish(CmsFetchResult r) {
      if (!done.isCompleted) done.complete(r);
    }

    CmsFetchResult successResult() => CmsFetchResult(
      CmsFetchStatus.success,
      rows: attendanceRows ?? const [],
      timetableJson: timetableJson,
      resultsJson: resultsJson,
      landingPath: landingPath,
      landingTitle: landingTitle,
      debugInfo: notes.join(' | '),
    );

    Future<String> describe(InAppWebViewController c, WebUri u) async =>
        'trace=${trace.join(" > ")} | ${await _describe(c, u)}';

    Future<void> startStep(InAppWebViewController c, int i) async {
      stepIndex = i;
      await c.loadUrl(
        urlRequest: URLRequest(url: WebUri('$cmsBaseUrl${steps[i].path}')),
      );
    }

    Future<void> advance(InAppWebViewController c) async {
      if (stepIndex + 1 < steps.length) {
        await startStep(c, stepIndex + 1);
        return;
      }
      finish(successResult());
    }

    Future<void> fillAndSubmit(InAppWebViewController c, WebUri url) async {
      fillAttempts++;
      fillInFlight = true;
      final res = await c
          .callAsyncJavaScript(
            functionBody: _fillJs,
            arguments: {
              'user': enrollment,
              'pass': password,
              'campus': campus ?? '',
              'role': role,
            },
          )
          .whenComplete(() => fillInFlight = false);

      if (res?.error == null) {
        final v = res?.value?.toString() ?? '';
        if (v == 'submitted') {
          clicked = true;
          return;
        }
        finish(
          CmsFetchResult(
            CmsFetchStatus.formNotFound,
            message:
                'Could not fill the CMS login form (the page layout may have changed).',
            debugInfo: '$v | ${await describe(c, url)}',
          ),
        );
        return;
      }

      // The JS context died. Either the click navigated (fine) or the page
      // reloaded before the click (then fill the fresh page once more).
      debugPrint('fill js error: ${res?.error}');
      await Future.delayed(const Duration(milliseconds: 1000));
      final st = await _pageState(c);
      final reloadedBeforeClick =
          st != null && st['pw'] == true && st['marker'] != true;
      if (reloadedBeforeClick && fillAttempts < 2) {
        trace.add('(refill)');
        await fillAndSubmit(c, url);
        return;
      }
      clicked = true;
    }

    // Start clean so the server always shows the login page.
    await CookieManager.instance().deleteAllCookies();

    final headless = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri('$cmsBaseUrl$entryPath')),
      initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
      onLoadStop: (c, url) async {
        if (done.isCompleted || url == null) return;
        trace.add(url.path);
        try {
          final path = url.path.toLowerCase();

          // 1) The page of the step we are waiting for.
          if (stepIndex >= 0 && path.contains(steps[stepIndex].pathLc)) {
            if (stepBusy) {
              trace.add('(duplicate load, ignored)');
              return;
            }
            stepBusy = true;
            try {
              final step = steps[stepIndex];
              if (step.name == 'attendance') {
                final r = await _extract(c);
                if (!r.ok) {
                  finish(r);
                  return;
                }
                attendanceRows = r.rows;
              } else if (step.name == 'timetable') {
                final x = await _extractText(
                  c,
                  _extractTimetableJs,
                  key: 'json',
                );
                if (x.text != null) {
                  timetableJson = x.text;
                } else {
                  notes.add('timetable: ${x.error}');
                }
              } else {
                final x = await _extractText(c, _extractResultsJs);
                if (x.text != null) {
                  resultsJson = x.text;
                } else {
                  notes.add('results: ${x.error}');
                }
              }
              await advance(c);
            } finally {
              stepBusy = false;
            }
            return;
          }

          // 2) Login page.
          if (path.contains('login.aspx')) {
            if (stepIndex >= 0) {
              // We were logged in and got sent back to the login page.
              if (attendanceRows != null) {
                notes.add('session ended before ${steps[stepIndex].name}');
                finish(successResult()); // keep what we already have
              } else {
                finish(
                  CmsFetchResult(
                    CmsFetchStatus.extractFailed,
                    message:
                        'The CMS session ended unexpectedly. Please try again.',
                    debugInfo: await describe(c, url),
                  ),
                );
              }
              return;
            }
            if (fillInFlight) {
              trace.add('(load during fill, ignored)');
              return;
            }
            if (clicked) {
              // A login page loaded after we clicked. Only count it as a
              // failed login if it is a NEW document (marker gone).
              final st = await _pageState(c);
              if (st != null && st['marker'] == true) {
                trace.add('(same document, ignored)');
                return;
              }
              await Future.delayed(
                const Duration(milliseconds: 800),
              ); // let alerts render
              finish(
                CmsFetchResult(
                  CmsFetchStatus.badCredentials,
                  message: isExecutive
                      ? 'Sign in was not successful. Check your email and password.'
                      : 'Sign in was not successful. Check your enrollment, password and campus.',
                  debugInfo: await describe(c, url),
                ),
              );
              return;
            }
            await fillAndSubmit(c, url);
            return;
          }

          // 3) Any other page.
          if (stepIndex < 0) {
            if (steps.isEmpty) {
              // Executive sign-in: nothing to read yet, report where we landed.
              landingPath = url.path;
              landingTitle = await c.getTitle();
              finish(successResult());
              return;
            }
            // Logged in (dashboard etc.): start reading the pages.
            await startStep(c, 0);
            return;
          }

          // A load event for a page we have already finished: ignore it.
          final alreadyDone = steps
              .take(stepIndex)
              .any((s) => path.contains(s.pathLc));
          if (alreadyDone) {
            trace.add('(stale load, ignored)');
            return;
          }

          if (stepIndex == 0) {
            finish(
              CmsFetchResult(
                CmsFetchStatus.extractFailed,
                message: 'Could not open the attendance page.',
                debugInfo: await describe(c, url),
              ),
            );
            return;
          }

          // An optional page redirected somewhere unexpected: skip it.
          notes.add('${steps[stepIndex].name}: unexpected page ${url.path}');
          await advance(c);
        } catch (e) {
          finish(
            CmsFetchResult(
              CmsFetchStatus.extractFailed,
              message: 'Unexpected error while talking to the CMS.',
              debugInfo: 'trace=${trace.join(" > ")} | $e',
            ),
          );
        }
      },
    );

    await headless.run();
    try {
      return await done.future.timeout(
        const Duration(seconds: 90),
        onTimeout: () => attendanceRows != null
            ? successResult() // got the important part, so keep it
            : CmsFetchResult(
                CmsFetchStatus.timeout,
                message: 'The CMS took too long to respond. Try again.',
                debugInfo: 'trace=${trace.join(" > ")}',
              ),
      );
    } finally {
      await headless.dispose();
    }
  }

  Future<CmsFetchResult> _extract(InAppWebViewController c) async {
    var last = '';
    // The table is server-rendered, but retry briefly in case of late scripts.
    for (var i = 0; i < 4; i++) {
      try {
        final raw = await c.evaluateJavascript(source: _extractJs);
        var text = raw?.toString() ?? '';
        if (text.startsWith('"') && text.endsWith('"')) {
          text = jsonDecode(text) as String;
        }
        final map = jsonDecode(text) as Map<String, dynamic>;
        if (map['rows'] != null) {
          final rows = (map['rows'] as List)
              .map(
                (r) => ParsedCourseRow(
                  courseName: r['course_name'] as String,
                  teacherName: r['teacher_name'] as String?,
                  hoursAttended: (r['hours_attended'] as num).toInt(),
                  hoursHeld: (r['hours_held'] as num).toInt(),
                ),
              )
              .toList();
          return CmsFetchResult(CmsFetchStatus.success, rows: rows);
        }
        last = map['error']?.toString() ?? text;
      } catch (e) {
        last = 'parse error: $e';
      }
      await Future.delayed(const Duration(milliseconds: 700));
    }
    return CmsFetchResult(
      CmsFetchStatus.extractFailed,
      message: 'Could not read your attendance page.',
      debugInfo: last,
    );
  }

  /// Runs an extractor script that returns JSON. With [key], returns that
  /// string field of the JSON; without it, returns the whole JSON text.
  Future<_Extracted> _extractText(
    InAppWebViewController c,
    String js, {
    String? key,
  }) async {
    var last = '';
    for (var i = 0; i < 3; i++) {
      try {
        final raw = await c.evaluateJavascript(source: js);
        var text = raw?.toString() ?? '';
        if (text.startsWith('"') && text.endsWith('"')) {
          text = jsonDecode(text) as String;
        }
        final map = jsonDecode(text) as Map<String, dynamic>;
        if (map['error'] != null) {
          last = map['error'].toString();
        } else if (key == null) {
          return _Extracted(text: text);
        } else if (map[key] is String) {
          return _Extracted(text: map[key] as String);
        } else {
          last = 'missing field $key';
        }
      } catch (e) {
        last = 'parse error: $e';
      }
      await Future.delayed(const Duration(milliseconds: 700));
    }
    return _Extracted(error: last);
  }

  Future<Map<String, dynamic>?> _pageState(InAppWebViewController c) async {
    try {
      var raw = (await c.evaluateJavascript(source: _stateJs))?.toString();
      if (raw == null || raw.isEmpty) return null;
      if (raw.startsWith('"') && raw.endsWith('"')) {
        raw = jsonDecode(raw) as String;
      }
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<String> _describe(InAppWebViewController c, WebUri url) async {
    final title = await c.getTitle();
    String extra;
    try {
      extra = (await c.evaluateJavascript(source: _diagJs))?.toString() ?? '';
    } catch (e) {
      extra = 'diag error: $e';
    }
    return 'url=${url.path} | title=$title | $extra';
  }
}
