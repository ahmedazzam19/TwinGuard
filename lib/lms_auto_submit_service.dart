import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'lms_client.dart';
import 'lms_credentials.dart';
import 'lms_job_store.dart';
import 'lms_submission_job.dart';

const String kLmsCmsBaseUrl = 'https://cms.bahria.edu.pk';

/// Runs the scheduled uploads. It works while the app process is alive: a
/// timer checks every 20 seconds, and the check also runs whenever the app
/// comes back to the foreground, so a job whose time passed while the app
/// slept is uploaded as soon as you open it again (if the deadline allows).
class LmsAutoSubmitService extends ChangeNotifier with WidgetsBindingObserver {
  LmsAutoSubmitService._();
  static final LmsAutoSubmitService instance = LmsAutoSubmitService._();

  final LmsJobStore _store = LmsJobStore();
  List<LmsSubmissionJob> _jobs = [];
  Timer? _timer;
  bool _started = false;
  bool _busy = false;
  String? _busyText;

  List<LmsSubmissionJob> get jobs => List.unmodifiable(_jobs);
  bool get busy => _busy;
  String? get busyText => _busyText;
  bool get hasCredentials => LmsCredentialVault.instance.hasCredentials;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _jobs = await _store.load();
    // A job left "running" means the app died mid-upload. Re-check it: the
    // upload step looks for an existing submission first, so no duplicates.
    _jobs = [
      for (final j in _jobs)
        j.status == JobStatus.running
            ? j.copyWith(
                status: JobStatus.scheduled,
                message: 'Interrupted, will re-check.',
              )
            : j,
    ];
    await _store.save(_jobs);
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => tick());
    notifyListeners();
    unawaited(tick());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // ---- user actions -----------------------------------------------------------

  /// Returns an error message, or null when the job was scheduled.
  Future<String?> schedule({
    required LmsAssignment assignment,
    required String pickedPath,
    required String pickedName,
    required DateTime submitAt,
  }) async {
    if (!isSupportedUploadName(pickedName)) {
      return 'The LMS accepts only ${kAllowedUploadExtensions.join(', ')} files.';
    }
    final bad = LmsSubmissionJob.validateSubmitAt(
      submitAt,
      assignment.deadline,
      DateTime.now(),
    );
    if (bad != null) return bad;
    if (_jobs.any(
      (j) =>
          !j.status.isFinal &&
          j.courseName == assignment.courseName &&
          j.assignmentTitle == assignment.title &&
          j.assignmentNo == assignment.no,
    )) {
      return 'This assignment already has a scheduled upload. Cancel it first.';
    }
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final safe = sanitizeUploadName(pickedName);
    try {
      final path = await _store.importFile(
        sourcePath: pickedPath,
        jobId: id,
        safeName: safe,
      );
      _jobs = [
        ..._jobs,
        LmsSubmissionJob(
          id: id,
          courseName: assignment.courseName,
          assignmentTitle: assignment.title,
          assignmentNo: assignment.no,
          filePath: path,
          fileName: safe,
          submitAt: submitAt,
          lmsDeadline: assignment.deadline,
        ),
      ];
      await _store.save(_jobs);
      notifyListeners();
      return null;
    } catch (e) {
      return 'Could not save the file inside the app: $e';
    }
  }

  Future<void> cancel(String id) async {
    final j = _find(id);
    if (j == null || j.status.isFinal || j.status == JobStatus.running) return;
    await _replace(
      j.copyWith(
        status: JobStatus.cancelled,
        message: 'Cancelled by you.',
        finishedAt: DateTime.now(),
      ),
    );
    await _store.deleteFile(j.filePath);
  }

  Future<void> remove(String id) async {
    final j = _find(id);
    if (j == null || j.status == JobStatus.running) return;
    _jobs = _jobs.where((x) => x.id != id).toList();
    await _store.deleteFile(j.filePath);
    await _store.save(_jobs);
    notifyListeners();
  }

  /// Uploads now instead of waiting for the chosen time.
  Future<void> submitNow(String id) async {
    final j = _find(id);
    if (j == null || j.status != JobStatus.scheduled) return;
    await _replace(j.copyWith(submitAt: DateTime.now(), clearRetryAt: true));
    await tick();
  }

  /// Opens the LMS and lists what can still be submitted.
  Future<List<LmsAssignment>> listOpenAssignments({
    void Function(String)? onStatus,
  }) async {
    final v = LmsCredentialVault.instance;
    if (!v.hasCredentials) {
      throw LmsException(
        LmsErrorKind.permanent,
        'Sign in to the CMS in this session first.',
      );
    }
    if (_busy) {
      throw LmsException(
        LmsErrorKind.temporary,
        'An upload is running. Try again in a moment.',
      );
    }
    _setBusy(true, 'Reading your LMS assignments...');
    LmsSession? s;
    try {
      s = await LmsSession.open(
        cmsBaseUrl: kLmsCmsBaseUrl,
        enrollment: v.enrollment!,
        password: v.password!,
        campus: v.campus!,
        onStatus: onStatus,
      );
      return await s.listOpenAssignments(onStatus: onStatus);
    } on LmsException catch (e) {
      if (e.kind == LmsErrorKind.badCredentials) v.clear();
      rethrow;
    } finally {
      await s?.close();
      _setBusy(false, null);
    }
  }

  // ---- the scheduler ------------------------------------------------------------

  Future<void> tick() async {
    if (_busy || !_started) return;
    final now = DateTime.now();

    // Past the deadline: nothing can be done, no need to sign in.
    for (final j in _jobs.where((j) => j.status == JobStatus.scheduled)) {
      if (j.isPastDeadline(now)) {
        await _replace(
          j.copyWith(
            status: JobStatus.missed,
            message:
                'The LMS deadline passed before the upload ran. '
                'Open the app earlier next time.',
            finishedAt: now,
          ),
          save: false,
        );
        await _store.deleteFile(j.filePath);
      }
    }
    await _store.save(_jobs);

    final due = _jobs.where((j) => j.isDue(now)).toList();
    if (due.isEmpty) {
      notifyListeners();
      return;
    }

    final v = LmsCredentialVault.instance;
    if (!v.hasCredentials) {
      for (final j in due) {
        await _replace(
          j.copyWith(
            message: 'Waiting: sign in to the CMS in this app to continue.',
          ),
          save: false,
        );
      }
      notifyListeners();
      return;
    }

    _setBusy(true, 'Signing in to upload...');
    for (final j in due) {
      await _replace(
        j.copyWith(status: JobStatus.running, message: 'Uploading...'),
        save: false,
      );
    }
    await _store.save(_jobs);

    LmsSession? s;
    try {
      s = await LmsSession.open(
        cmsBaseUrl: kLmsCmsBaseUrl,
        enrollment: v.enrollment!,
        password: v.password!,
        campus: v.campus!,
        onStatus: (t) => _setBusy(true, t),
      );
      for (final j in due) {
        _setBusy(true, 'Uploading ${j.assignmentTitle}...');
        try {
          final out = await s.submit(_find(j.id) ?? j);
          await _finish(j.id, out.status, out.message);
        } on LmsException catch (e) {
          await _failOne(j.id, e);
        } catch (e) {
          await _failOne(
            j.id,
            LmsException(LmsErrorKind.temporary, 'Unexpected error: $e'),
          );
        }
      }
    } on LmsException catch (e) {
      if (e.kind == LmsErrorKind.badCredentials) v.clear();
      for (final j in due) {
        await _failOne(j.id, e);
      }
    } catch (e) {
      for (final j in due) {
        await _failOne(
          j.id,
          LmsException(LmsErrorKind.temporary, 'Unexpected error: $e'),
        );
      }
    } finally {
      await s?.close();
      _setBusy(false, null);
    }
  }

  // ---- helpers ----------------------------------------------------------------

  LmsSubmissionJob? _find(String id) {
    for (final j in _jobs) {
      if (j.id == id) return j;
    }
    return null;
  }

  Future<void> _replace(LmsSubmissionJob j, {bool save = true}) async {
    _jobs = [for (final x in _jobs) x.id == j.id ? j : x];
    if (save) await _store.save(_jobs);
    notifyListeners();
  }

  Future<void> _finish(String id, JobStatus status, String message) async {
    final j = _find(id);
    if (j == null) return;
    await _replace(
      j.copyWith(
        status: status,
        message: message,
        clearRetryAt: true,
        finishedAt: DateTime.now(),
      ),
    );
    // Keep the copy only while it may still be needed.
    if (status != JobStatus.scheduled) await _store.deleteFile(j.filePath);
  }

  Future<void> _failOne(String id, LmsException e) async {
    final j = _find(id);
    if (j == null) return;
    if (kDebugMode && e.debug.isNotEmpty) debugPrint('LMS: ${e.debug}');
    if (e.retryable) {
      final next = j.afterRetryableFailure(DateTime.now(), e.message);
      await _replace(next);
      if (next.status.isFinal) await _store.deleteFile(j.filePath);
    } else {
      await _finish(j.id, JobStatus.failed, e.message);
    }
  }

  void _setBusy(bool b, String? text) {
    _busy = b;
    _busyText = text;
    notifyListeners();
  }
}
