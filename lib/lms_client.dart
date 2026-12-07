// Talks to the CMS and the LMS inside ONE invisible WebView:
//   CMS login -> /Sys/Common/GoToLMS.aspx (the "Go To LMS" menu item) ->
//   LMS Assignments page -> upload.
// The upload is a normal multipart POST to the LMS's own form action
// (includes/studentprocess.php?s=assignmentSubmissionAdd), sent from inside
// the page, so the LMS sees exactly what a browser would send.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'lms_submission_job.dart';

const String kCmsGoToLmsPath = '/Sys/Common/GoToLMS.aspx';
const String kCmsStudentLoginPath = '/Logins/Student/Login.aspx';

/// Largest file we push through the WebView bridge (base64 grows it by 1/3).
const int kMaxUploadBytes = 15 * 1024 * 1024;

enum LmsErrorKind { badCredentials, temporary, permanent }

class LmsException implements Exception {
  LmsException(this.kind, this.message, [this.debug = '']);
  final LmsErrorKind kind;
  final String message;
  final String debug;
  bool get retryable => kind == LmsErrorKind.temporary;
  @override
  String toString() => message;
}

/// One row of the LMS Assignments table.
class LmsAssignment {
  LmsAssignment({
    required this.courseName,
    required this.no,
    required this.title,
    required this.submitted,
    required this.exceeded,
    required this.modalSelector,
    required this.deadline,
    required this.deadlineText,
  });

  final String courseName;
  final String no;
  final String title;

  /// The LMS already holds a submission from you.
  final bool submitted;

  /// The LMS shows "Deadline Exceeded".
  final bool exceeded;

  /// CSS selector of the Submit pop-up; empty when the LMS shows no Submit button.
  final String modalSelector;
  final DateTime? deadline;
  final String deadlineText;

  bool get canSubmit => modalSelector.isNotEmpty && !submitted && !exceeded;
}

class LmsSubmitOutcome {
  const LmsSubmitOutcome(this.status, this.message);
  final JobStatus status;
  final String message;
}

class _Course {
  _Course(this.value, this.name);
  final String value;
  final String name;
}

class LmsSession {
  LmsSession._(this._cmsBase);

  final String _cmsBase;
  HeadlessInAppWebView? _headless;
  InAppWebViewController? _c;
  Completer<void>? _waiter;

  String _lmsDir = ''; // e.g. https://lms.bahria.edu.pk/Student/
  String _semesterValue = '';
  List<_Course> _courses = [];

  // Same login-form fill as CmsHeadlessClient (see its comments there).
  static const String _fillJs = r'''
    const pw = document.querySelector('input[name$="tbPassword"], input[type=password]');
    if (!pw) return 'no-password-field';
    const root = pw.form || document;
    const userEl = root.querySelector('input[name$="tbEnrollment"]');
    if (!userEl) return 'no-username-field';
    const fire = (el, names) => names.forEach(n => el.dispatchEvent(new Event(n, { bubbles: true })));
    const setVal = (el, v) => {
      const d = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), 'value');
      if (d && d.set) d.set.call(el, v); else el.value = v;
      fire(el, ['input', 'change']);
    };
    setVal(userEl, user);
    setVal(pw, pass);
    const sel = root.querySelector('select[name$="ddlInstituteID"]') || root.querySelector('select');
    if (sel && campus) {
      const want = campus.toLowerCase();
      const opt = Array.from(sel.options).find(o => o.value.toLowerCase() === want);
      if (!opt) return 'campus-not-found';
      sel.value = opt.value;
      fire(sel, ['change']);
    }
    const jsFlag = document.getElementById('hfJsEnabled');
    if (jsFlag && jsFlag.value === '0') jsFlag.value = '1';
    const btn = document.getElementById('BodyPH_btnLogin') ||
      root.querySelector('input[type=submit], button[type=submit]');
    if (!btn) return 'no-submit-button';
    if (typeof Page_ClientValidate === 'function' &&
        !Page_ClientValidate(btn.getAttribute('data-validationgroup') || 'Login')) {
      return 'validation-failed';
    }
    window.__lmsTwinSubmitted = true;
    btn.click();
    return 'submitted';
  ''';

  static const String _hasFormJs =
      r'''!!document.querySelector('input[name$="tbPassword"], input[type=password]')''';

  static const String _stateJs =
      r'''JSON.stringify({pw: !!document.querySelector('input[type=password]'), marker: window.__lmsTwinSubmitted === true})''';

  static const String _nudgeJs = r'''
(function () {
  try {
    var b = document.getElementById('BodyPH_btnLogin');
    var h = b && b.getAttribute('href');
    if (h && h.toLowerCase().indexOf('javascript:') === 0) { (new Function(h.substring(11)))(); return 'href'; }
    if (b) { b.click(); return 'click'; }
    return 'no-button';
  } catch (e) { return 'error: ' + e; }
})();
''';

  // Reads the LMS Assignments page: semester + course drop-downs and the table.
  // Column order (from the real page): 0 No, 1 Title, 2 Assignment/Remarks,
  // 3 Added Submission, 4 Marks, 5 Returned, 6 Action, 7 Deadline.
  static const String _extractJs = r'''
(function () {
  try {
    var out = {semester: '', courses: [], rows: []};
    var sem = document.getElementById('semesterId');
    if (sem && sem.selectedIndex >= 0) out.semester = sem.options[sem.selectedIndex].value;
    var cs = document.getElementById('courseId');
    if (cs) Array.prototype.forEach.call(cs.options, function (o) {
      if (o.value) out.courses.push({value: o.value, name: o.text.replace(/\s+/g, ' ').trim()});
    });
    document.querySelectorAll('table.table tr').forEach(function (tr) {
      var td = Array.prototype.filter.call(tr.children, function (x) { return x.tagName === 'TD'; });
      if (td.length < 8) return;
      var act = td[6].querySelector('a[data-target^="#modal-assignment-solution"]');
      var dl = [];
      td[7].querySelectorAll('small').forEach(function (s) { dl.push(s.textContent.trim()); });
      out.rows.push({
        no: td[0].textContent.trim(),
        title: td[1].textContent.replace(/\s+/g, ' ').trim(),
        submitted: !!td[3].querySelector('a[href*="Download.php"]'),
        exceeded: /deadline exceeded/i.test(td[6].textContent),
        modal: act ? act.getAttribute('data-target') : '',
        deadlines: dl
      });
    });
    return JSON.stringify(out);
  } catch (e) { return JSON.stringify({error: String(e)}); }
})();
''';

  // Sends the file through the Submit pop-up's own form.
  static const String _uploadJs = r'''
  const modal = document.querySelector(modalSel);
  if (!modal) return JSON.stringify({ok: false, error: 'modal-not-found'});
  const form = modal.querySelector('form');
  if (!form) return JSON.stringify({ok: false, error: 'form-not-found'});
  try {
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    const file = new File([bytes], fileName, {type: mime});
    const fd = new FormData(form);
    fd.set('assignmentSubmissionFile', file, fileName);
    const r = await fetch(form.action, {method: 'POST', body: fd, credentials: 'same-origin', redirect: 'follow'});
    return JSON.stringify({ok: r.ok, status: r.status});
  } catch (e) {
    return JSON.stringify({ok: false, error: 'fetch-failed: ' + e});
  }
  ''';

  /// Signs in to the CMS, opens the LMS and returns a ready session.
  /// Always call [close] when done.
  static Future<LmsSession> open({
    required String cmsBaseUrl,
    required String enrollment,
    required String password,
    required String campus,
    void Function(String)? onStatus,
  }) async {
    final s = LmsSession._(cmsBaseUrl);
    try {
      await s._start(cmsBaseUrl, onStatus);
      await s._login(enrollment, password, campus, onStatus);
      await s._enterLms(onStatus);
      return s;
    } catch (_) {
      await s.close();
      rethrow;
    }
  }

  Future<void> close() async {
    final h = _headless;
    _headless = null;
    if (h == null) return;
    try {
      await h.dispose().timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  // ---- low level ----------------------------------------------------------

  Completer<void> _newWaiter() => _waiter = Completer<void>();

  Never _timeout(String what) => throw LmsException(
    LmsErrorKind.temporary,
    'The CMS/LMS is slow or not responding ($what).',
  );

  Future<void> _start(String cmsBase, void Function(String)? st) async {
    st?.call('Opening the CMS...');
    try {
      await CookieManager.instance().deleteAllCookies().timeout(
        const Duration(seconds: 5),
      );
    } catch (_) {}
    final w = _newWaiter();
    _headless = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(
        url: WebUri('$cmsBase$kCmsStudentLoginPath'),
      ),
      initialSize: const Size(412, 915),
      initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
      onWebViewCreated: (c) => _c = c,
      onLoadStop: (c, url) {
        final u = url?.toString().toLowerCase() ?? '';
        if (u.startsWith('javascript:')) return;
        if (_waiter != null && !_waiter!.isCompleted) _waiter!.complete();
      },
    );
    try {
      await _headless!.run().timeout(const Duration(seconds: 20));
      await w.future.timeout(const Duration(seconds: 40));
    } on TimeoutException {
      _timeout('page did not load');
    }
  }

  Future<void> _go(String url, {int seconds = 40}) async {
    final w = _newWaiter();
    try {
      await _c!
          .loadUrl(urlRequest: URLRequest(url: WebUri(url)))
          .timeout(const Duration(seconds: 10));
      await w.future.timeout(Duration(seconds: seconds));
    } on TimeoutException {
      _timeout('loading ${Uri.parse(url).path}');
    }
  }

  Future<String> _eval(String js, {int seconds = 10}) async {
    final raw = await _c!
        .evaluateJavascript(source: js)
        .timeout(Duration(seconds: seconds));
    var t = raw?.toString() ?? '';
    if (t.startsWith('"') && t.endsWith('"')) {
      try {
        t = jsonDecode(t) as String;
      } catch (_) {}
    }
    return t;
  }

  Future<Map<String, dynamic>?> _pageState() async {
    try {
      return jsonDecode(await _eval(_stateJs, seconds: 8))
          as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  // ---- steps ----------------------------------------------------------------

  Future<void> _login(
    String user,
    String pass,
    String campus,
    void Function(String)? st,
  ) async {
    st?.call('Signing in...');
    final until = DateTime.now().add(const Duration(seconds: 15));
    var hasForm = false;
    while (DateTime.now().isBefore(until)) {
      try {
        hasForm = (await _eval(_hasFormJs, seconds: 5)) == 'true';
      } catch (_) {}
      if (hasForm) break;
      await Future.delayed(const Duration(milliseconds: 500));
    }
    if (!hasForm) {
      throw LmsException(
        LmsErrorKind.temporary,
        'The CMS login page did not finish loading.',
      );
    }

    final w = _newWaiter();
    dynamic res;
    try {
      res = await _c!
          .callAsyncJavaScript(
            functionBody: _fillJs,
            arguments: {'user': user, 'pass': pass, 'campus': campus},
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      debugPrint('lms login fill: $e'); // navigation during the call is fine
    }
    final v = res?.value?.toString();
    if (v != null && v != 'submitted') {
      throw LmsException(
        LmsErrorKind.permanent,
        'Could not fill the CMS login form ($v).',
      );
    }

    // Wait for the page that follows the click; nudge once if nothing happens.
    try {
      await w.future.timeout(const Duration(seconds: 12));
    } on TimeoutException {
      try {
        await _eval(_nudgeJs, seconds: 8);
      } catch (_) {}
      try {
        await w.future.timeout(const Duration(seconds: 25));
      } on TimeoutException {
        _timeout('sign-in');
      }
    }

    for (var i = 0; i < 2; i++) {
      final u = await _c!.getUrl();
      final onLogin = (u?.path.toLowerCase() ?? '').contains('login.aspx');
      if (!onLogin) return; // signed in
      final stt = await _pageState();
      if (stt != null && stt['marker'] == true) {
        // Same document: a stray load event, not a real answer. Wait once more.
        final w2 = _newWaiter();
        try {
          await w2.future.timeout(const Duration(seconds: 20));
          continue;
        } on TimeoutException {
          _timeout('sign-in');
        }
      }
      throw LmsException(
        LmsErrorKind.badCredentials,
        'The CMS rejected your enrollment, password or campus. '
        'Sign in to the app again.',
      );
    }
  }

  Future<void> _enterLms(void Function(String)? st) async {
    st?.call('Opening the LMS...');
    final cmsHost = Uri.parse(_cmsBase).host;
    try {
      await _go('$_cmsBase$kCmsGoToLmsPath', seconds: 30);
    } on LmsException {
      // The redirect chain may still be running; the poll below decides.
    }
    final until = DateTime.now().add(const Duration(seconds: 30));
    Uri? landed;
    while (DateTime.now().isBefore(until)) {
      try {
        final u = await _c!.getUrl();
        if (u != null &&
            u.host != cmsHost &&
            u.path.toLowerCase().endsWith('.php')) {
          landed = Uri.parse(u.toString());
          break;
        }
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 600));
    }
    if (landed == null) {
      throw LmsException(
        LmsErrorKind.temporary,
        'Could not open the LMS from the CMS.',
      );
    }
    var dir = landed.path.substring(0, landed.path.lastIndexOf('/') + 1);
    if (!dir.toLowerCase().contains('/student/')) dir = '/Student/';
    _lmsDir = '${landed.scheme}://${landed.host}$dir';
  }

  Future<Map<String, dynamic>> _readAssignmentsPage() async {
    for (var i = 0; i < 3; i++) {
      try {
        final m = jsonDecode(await _eval(_extractJs)) as Map<String, dynamic>;
        if (m['error'] == null) return m;
      } catch (e) {
        debugPrint('lms extract: $e');
      }
      await Future.delayed(const Duration(milliseconds: 700));
    }
    throw LmsException(
      LmsErrorKind.permanent,
      'Could not read the LMS Assignments page (its layout may have changed).',
    );
  }

  Future<void> _loadCourseList() async {
    if (_courses.isNotEmpty) return;
    await _go('${_lmsDir}Assignments.php');
    final m = await _readAssignmentsPage();
    _semesterValue = m['semester'] as String? ?? '';
    _courses = [
      for (final c in (m['courses'] as List? ?? []))
        _Course(c['value'] as String, c['name'] as String),
    ];
    if (_courses.isEmpty) {
      throw LmsException(
        LmsErrorKind.permanent,
        'The LMS shows no registered courses.',
      );
    }
  }

  String _courseUrl(_Course c) =>
      '${_lmsDir}Assignments.php?s=${Uri.encodeQueryComponent(_semesterValue)}'
      '&oc=${Uri.encodeQueryComponent(c.value)}';

  Future<List<LmsAssignment>> _rowsFor(_Course c) async {
    await _go(_courseUrl(c));
    final m = await _readAssignmentsPage();
    return [
      for (final r in (m['rows'] as List? ?? []))
        LmsAssignment(
          courseName: c.name,
          no: r['no'] as String,
          title: r['title'] as String,
          submitted: r['submitted'] == true,
          exceeded: r['exceeded'] == true,
          modalSelector: r['modal'] as String? ?? '',
          deadline: latestDeadline(
            (r['deadlines'] as List).map((e) => e.toString()),
          ),
          deadlineText: (r['deadlines'] as List).join(' / '),
        ),
    ];
  }

  // ---- public ----------------------------------------------------------------

  /// Every assignment of the current semester that can still be submitted.
  Future<List<LmsAssignment>> listOpenAssignments({
    void Function(String)? onStatus,
  }) async {
    await _loadCourseList();
    final open = <LmsAssignment>[];
    for (var i = 0; i < _courses.length; i++) {
      onStatus?.call(
        'Reading assignments (${i + 1}/${_courses.length}): ${_courses[i].name}',
      );
      open.addAll((await _rowsFor(_courses[i])).where((a) => a.canSubmit));
    }
    return open;
  }

  LmsAssignment? _match(List<LmsAssignment> rows, LmsSubmissionJob job) {
    final t = normalizeName(job.assignmentTitle);
    final exact = rows.where(
      (r) => r.no == job.assignmentNo && normalizeName(r.title) == t,
    );
    if (exact.isNotEmpty) return exact.first;
    final byTitle = rows.where((r) => normalizeName(r.title) == t).toList();
    return byTitle.length == 1 ? byTitle.first : null;
  }

  /// Uploads the job's file. Never overwrites an existing LMS submission.
  /// Temporary problems throw a retryable [LmsException].
  Future<LmsSubmitOutcome> submit(LmsSubmissionJob job) async {
    await _loadCourseList();
    final want = normalizeName(job.courseName);
    final course = _courses.firstWhere(
      (c) => normalizeName(c.name) == want,
      orElse: () => throw LmsException(
        LmsErrorKind.permanent,
        'Course "${job.courseName}" was not found on the LMS.',
      ),
    );

    var row = _match(await _rowsFor(course), job);
    if (row == null) {
      return const LmsSubmitOutcome(
        JobStatus.failed,
        'The assignment was not found on the LMS (removed or renamed?).',
      );
    }
    if (row.submitted) {
      return const LmsSubmitOutcome(
        JobStatus.skipped,
        'The LMS already has a submission, so nothing was overwritten.',
      );
    }
    if (row.exceeded) {
      return const LmsSubmitOutcome(
        JobStatus.missed,
        'The LMS deadline had already passed.',
      );
    }
    if (!row.canSubmit) {
      return const LmsSubmitOutcome(
        JobStatus.failed,
        'The LMS is not showing a Submit button for this assignment.',
      );
    }

    final file = File(job.filePath);
    if (!await file.exists()) {
      return const LmsSubmitOutcome(
        JobStatus.failed,
        'The saved file is missing from the phone.',
      );
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > kMaxUploadBytes) {
      return const LmsSubmitOutcome(
        JobStatus.failed,
        'The file is larger than 15 MB.',
      );
    }

    final res = await _c!
        .callAsyncJavaScript(
          functionBody: _uploadJs,
          arguments: {
            'modalSel': row.modalSelector,
            'b64': base64Encode(bytes),
            'fileName': job.fileName,
            'mime': mimeForName(job.fileName),
          },
        )
        .timeout(
          const Duration(seconds: 120),
          onTimeout: () => _timeout('uploading the file'),
        );
    Map<String, dynamic> out = {};
    try {
      out = jsonDecode(res?.value?.toString() ?? '{}') as Map<String, dynamic>;
    } catch (_) {}
    final err = out['error']?.toString();
    if (err != null && err.startsWith('fetch-failed')) {
      // Unknown whether it arrived: the retry re-checks before uploading.
      throw LmsException(LmsErrorKind.temporary, 'The upload was interrupted.');
    }
    if (err != null) {
      return LmsSubmitOutcome(JobStatus.failed, 'Upload failed ($err).');
    }

    // Trust only what the LMS shows afterwards.
    row = _match(await _rowsFor(course), job);
    if (row != null && row.submitted) {
      return const LmsSubmitOutcome(
        JobStatus.submitted,
        'Uploaded and confirmed on the LMS.',
      );
    }
    return const LmsSubmitOutcome(
      JobStatus.failed,
      'The file was sent but the LMS does not show it. Check the file type '
      'and size on the LMS.',
    );
  }
}
