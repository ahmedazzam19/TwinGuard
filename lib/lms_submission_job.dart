import 'dart:convert';

enum JobStatus {
  scheduled,
  running,
  submitted,
  failed,
  missed,
  skipped,
  cancelled,
}

extension JobStatusX on JobStatus {
  bool get isFinal =>
      this == JobStatus.submitted ||
      this == JobStatus.failed ||
      this == JobStatus.missed ||
      this == JobStatus.skipped ||
      this == JobStatus.cancelled;

  String get label => switch (this) {
    JobStatus.scheduled => 'Scheduled',
    JobStatus.running => 'Uploading...',
    JobStatus.submitted => 'Submitted',
    JobStatus.failed => 'Failed',
    JobStatus.missed => 'Missed',
    JobStatus.skipped => 'Skipped',
    JobStatus.cancelled => 'Cancelled',
  };
}

const int kMaxJobAttempts = 3;
const Duration kRetryDelay = Duration(minutes: 3);

class LmsSubmissionJob {
  const LmsSubmissionJob({
    required this.id,
    required this.courseName,
    required this.assignmentTitle,
    required this.assignmentNo,
    required this.filePath,
    required this.fileName,
    required this.submitAt,
    required this.lmsDeadline,
    this.status = JobStatus.scheduled,
    this.message = '',
    this.attempts = 0,
    this.retryAt,
    this.finishedAt,
  });

  final String id;
  final String courseName;
  final String assignmentTitle;

  /// The "Assign. No." column, used only to tell apart two assignments that
  /// share a title.
  final String assignmentNo;

  /// Copy of the file kept inside the app's own storage.
  final String filePath;

  /// Name the LMS will receive (already cleaned, see [sanitizeUploadName]).
  final String fileName;

  /// When the app should upload it.
  final DateTime submitAt;

  /// The LMS deadline read from the LMS page, if it could be understood.
  final DateTime? lmsDeadline;

  final JobStatus status;
  final String message;
  final int attempts;
  final DateTime? retryAt;
  final DateTime? finishedAt;

  /// The moment this job should next be tried.
  DateTime get runAt => retryAt ?? submitAt;

  bool isDue(DateTime now) =>
      status == JobStatus.scheduled && !now.isBefore(runAt);

  bool isPastDeadline(DateTime now) =>
      lmsDeadline != null && now.isAfter(lmsDeadline!);

  LmsSubmissionJob copyWith({
    JobStatus? status,
    String? message,
    int? attempts,
    DateTime? submitAt,
    DateTime? retryAt,
    bool clearRetryAt = false,
    DateTime? finishedAt,
  }) {
    return LmsSubmissionJob(
      id: id,
      courseName: courseName,
      assignmentTitle: assignmentTitle,
      assignmentNo: assignmentNo,
      filePath: filePath,
      fileName: fileName,
      submitAt: submitAt ?? this.submitAt,
      lmsDeadline: lmsDeadline,
      status: status ?? this.status,
      message: message ?? this.message,
      attempts: attempts ?? this.attempts,
      retryAt: clearRetryAt ? null : (retryAt ?? this.retryAt),
      finishedAt: finishedAt ?? this.finishedAt,
    );
  }

  /// Called after a TEMPORARY failure (CMS/LMS slow or unreachable).
  /// Schedules another try shortly, unless the attempts ran out or the next
  /// try would already be after the deadline.
  LmsSubmissionJob afterRetryableFailure(DateTime now, String why) {
    final next = now.add(kRetryDelay);
    final used = attempts + 1;
    final tooLate = lmsDeadline != null && next.isAfter(lmsDeadline!);
    if (used >= kMaxJobAttempts || tooLate) {
      return copyWith(
        status: JobStatus.failed,
        attempts: used,
        message: tooLate
            ? '$why No time left for another try before the deadline.'
            : '$why Gave up after $used tries.',
        clearRetryAt: true,
        finishedAt: now,
      );
    }
    return copyWith(
      status: JobStatus.scheduled,
      attempts: used,
      retryAt: next,
      message: '$why Trying again at ${_hm(next)}.',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'courseName': courseName,
    'assignmentTitle': assignmentTitle,
    'assignmentNo': assignmentNo,
    'filePath': filePath,
    'fileName': fileName,
    'submitAt': submitAt.toIso8601String(),
    'lmsDeadline': lmsDeadline?.toIso8601String(),
    'status': status.name,
    'message': message,
    'attempts': attempts,
    'retryAt': retryAt?.toIso8601String(),
    'finishedAt': finishedAt?.toIso8601String(),
  };

  factory LmsSubmissionJob.fromJson(Map<String, dynamic> j) {
    DateTime? dt(Object? v) => v is String ? DateTime.tryParse(v) : null;
    return LmsSubmissionJob(
      id: j['id'] as String,
      courseName: j['courseName'] as String? ?? '',
      assignmentTitle: j['assignmentTitle'] as String? ?? '',
      assignmentNo: j['assignmentNo'] as String? ?? '',
      filePath: j['filePath'] as String? ?? '',
      fileName: j['fileName'] as String? ?? '',
      submitAt: dt(j['submitAt']) ?? DateTime.now(),
      lmsDeadline: dt(j['lmsDeadline']),
      status: JobStatus.values.firstWhere(
        (s) => s.name == j['status'],
        orElse: () => JobStatus.failed,
      ),
      message: j['message'] as String? ?? '',
      attempts: (j['attempts'] as num?)?.toInt() ?? 0,
      retryAt: dt(j['retryAt']),
      finishedAt: dt(j['finishedAt']),
    );
  }

  static String encodeList(List<LmsSubmissionJob> jobs) =>
      jsonEncode(jobs.map((j) => j.toJson()).toList());

  static List<LmsSubmissionJob> decodeList(String raw) {
    final out = <LmsSubmissionJob>[];
    for (final e in jsonDecode(raw) as List) {
      try {
        out.add(LmsSubmissionJob.fromJson(e as Map<String, dynamic>));
      } catch (_) {
        // Skip one damaged entry rather than losing the whole list.
      }
    }
    return out;
  }

  /// Returns a message if [submitAt] is not acceptable, otherwise null.
  static String? validateSubmitAt(
    DateTime submitAt,
    DateTime? deadline,
    DateTime now,
  ) {
    if (deadline != null && !submitAt.isBefore(deadline)) {
      return 'Pick a time BEFORE the LMS deadline (${formatDateTime(deadline)}).';
    }
    if (deadline != null &&
        submitAt.isAfter(deadline.subtract(const Duration(minutes: 5)))) {
      return 'Leave at least 5 minutes before the deadline, so a retry is possible.';
    }
    if (submitAt.isBefore(now.subtract(const Duration(minutes: 1)))) {
      return 'That time has already passed.';
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Pure helpers
// ---------------------------------------------------------------------------

const List<String> kAllowedUploadExtensions = [
  'pdf',
  'doc',
  'docx',
  'xls',
  'xlsx',
  'zip',
];

const Map<String, String> _mimeByExt = {
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'zip': 'application/zip',
};

String fileExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

bool isSupportedUploadName(String name) =>
    kAllowedUploadExtensions.contains(fileExtension(name));

String mimeForName(String name) =>
    _mimeByExt[fileExtension(name)] ?? 'application/octet-stream';

/// The LMS says: "DO NOT USE SPECIAL SYMBOLS (#, $ etc) IN FILE NAME" and only
/// accepts .pdf .doc .docx .xls .xlsx .zip. This keeps letters, digits, dot,
/// dash and underscore, and turns everything else into an underscore.
String sanitizeUploadName(String original) {
  var name = original.replaceAll('\\', '/').split('/').last.trim();
  final ext = fileExtension(name);
  var base = ext.isEmpty
      ? name
      : name.substring(0, name.length - ext.length - 1);
  base = base
      .replaceAll(RegExp(r'\s+'), '_')
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^[._-]+|[._-]+$'), '');
  if (base.length > 80) base = base.substring(0, 80);
  if (base.isEmpty) base = 'assignment';
  return ext.isEmpty ? base : '$base.$ext';
}

const Map<String, int> _months = {
  'january': 1,
  'february': 2,
  'march': 3,
  'april': 4,
  'may': 5,
  'june': 6,
  'july': 7,
  'august': 8,
  'september': 9,
  'october': 10,
  'november': 11,
  'december': 12,
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'sept': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

final RegExp _deadlineRe = RegExp(
  r'(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})\s*-\s*(\d{1,2}):(\d{2})\s*([AaPp][Mm])',
);

/// Reads LMS deadline text such as "13 December 2026-11:55 pm" or
/// "4 September 2026 - 11:55 pm". Returns null if it cannot be understood.
DateTime? parseLmsDeadline(String text) {
  final m = _deadlineRe.firstMatch(text);
  if (m == null) return null;
  final day = int.parse(m.group(1)!);
  final month = _months[m.group(2)!.toLowerCase()];
  final year = int.parse(m.group(3)!);
  var hour = int.parse(m.group(4)!);
  final minute = int.parse(m.group(5)!);
  if (month == null || hour < 1 || hour > 12 || minute > 59) return null;
  final pm = m.group(6)!.toLowerCase() == 'pm';
  if (hour == 12) hour = 0;
  if (pm) hour += 12;
  return DateTime(year, month, day, hour, minute);
}

/// Of the deadline labels on a row (Actual, Extended...), the LATEST one wins.
DateTime? latestDeadline(Iterable<String> texts) {
  DateTime? best;
  for (final t in texts) {
    final d = parseLmsDeadline(t);
    if (d != null && (best == null || d.isAfter(best))) best = d;
  }
  return best;
}

String normalizeName(String s) =>
    s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

String _two(int n) => n.toString().padLeft(2, '0');

String _hm(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${_two(d.minute)} ${d.hour >= 12 ? 'PM' : 'AM'}';
}

const List<String> _monShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String formatDateTime(DateTime d) =>
    '${d.day} ${_monShort[d.month - 1]} ${d.year}, ${_hm(d)}';
