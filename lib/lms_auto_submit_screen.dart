import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'lms_auto_submit_service.dart';
import 'lms_client.dart';
import 'lms_submission_job.dart';

class _C {
  static const bg = Color(0xFFF5F4FB);
  static const ink = Color(0xFF14112B);
  static const sub = Color(0xFF6B6A85);
  static const line = Color(0xFFE8E6F4);
  static const primary = Color(0xFF6D5EF5);
  static const lime = Color(0xFFC6F432);
  static const green = Color(0xFF0E9F6E);
  static const amber = Color(0xFFD97706);
  static const red = Color(0xFFE5484D);
}

Color _statusColor(JobStatus s) => switch (s) {
  JobStatus.scheduled => _C.primary,
  JobStatus.running => _C.amber,
  JobStatus.submitted => _C.green,
  JobStatus.skipped => _C.sub,
  JobStatus.cancelled => _C.sub,
  JobStatus.failed => _C.red,
  JobStatus.missed => _C.red,
};

/// The "Submit" tab: your scheduled LMS uploads.
class LmsAutoSubmitScreen extends StatelessWidget {
  const LmsAutoSubmitScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final svc = LmsAutoSubmitService.instance;
    return Scaffold(
      backgroundColor: _C.bg,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: svc,
          builder: (context, _) {
            final jobs = svc.jobs.reversed.toList();
            return ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                const Text(
                  'Auto-submit to LMS',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: _C.ink,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Pick a file and a time. The app signs in to your CMS, opens '
                  'the LMS and uploads it for you.',
                  style: TextStyle(color: _C.sub, height: 1.35),
                ),
                const SizedBox(height: 12),
                _notice(svc),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _C.ink,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const NewLmsJobScreen()),
                  ),
                  icon: const Icon(Icons.add_circle_outline, color: _C.lime),
                  label: const Text('Schedule an upload'),
                ),
                if (svc.busy) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          svc.busyText ?? 'Working...',
                          style: const TextStyle(color: _C.sub),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                if (jobs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text(
                        'No scheduled uploads yet.',
                        style: TextStyle(color: _C.sub),
                      ),
                    ),
                  )
                else
                  for (final j in jobs) _JobCard(job: j, svc: svc),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _notice(LmsAutoSubmitService svc) {
    final ok = svc.hasCredentials;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _C.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                ok ? Icons.lock_outline : Icons.warning_amber_rounded,
                size: 18,
                color: ok ? _C.green : _C.amber,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ok
                      ? 'Signed in for this session'
                      : 'Sign in to the CMS again to enable uploads',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _C.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Keep the app open (or reopen it) before the time you choose. '
            'Your password is kept in memory only, never saved, so after the '
            'app is closed it cannot upload until you sign in again. If you '
            'open the app after the chosen time but before the LMS deadline, '
            'the upload runs right away.',
            style: TextStyle(color: _C.sub, fontSize: 12.5, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job, required this.svc});
  final LmsSubmissionJob job;
  final LmsAutoSubmitService svc;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(job.status);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _C.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  job.assignmentTitle,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: _C.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  job.status.label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(job.courseName, style: const TextStyle(color: _C.sub)),
          const SizedBox(height: 8),
          _line(Icons.attach_file, job.fileName),
          _line(Icons.schedule, 'Upload at ${formatDateTime(job.runAt)}'),
          if (job.lmsDeadline != null)
            _line(
              Icons.flag_outlined,
              'LMS deadline ${formatDateTime(job.lmsDeadline!)}',
            ),
          if (job.message.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              job.message,
              style: TextStyle(color: color, fontSize: 12.5, height: 1.35),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (job.status == JobStatus.scheduled) ...[
                TextButton(
                  onPressed: svc.busy ? null : () => svc.submitNow(job.id),
                  child: const Text('Submit now'),
                ),
                TextButton(
                  onPressed: () => svc.cancel(job.id),
                  child: const Text('Cancel'),
                ),
              ] else if (job.status.isFinal)
                TextButton(
                  onPressed: () => svc.remove(job.id),
                  child: const Text('Remove'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Row(
      children: [
        Icon(icon, size: 15, color: _C.sub),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: _C.ink, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// New upload: load open assignments -> choose -> pick file -> pick time
// ---------------------------------------------------------------------------

class NewLmsJobScreen extends StatefulWidget {
  const NewLmsJobScreen({super.key});

  @override
  State<NewLmsJobScreen> createState() => _NewLmsJobScreenState();
}

class _NewLmsJobScreenState extends State<NewLmsJobScreen> {
  final _svc = LmsAutoSubmitService.instance;

  bool _loading = true;
  String _status = 'Opening the LMS...';
  String? _error;
  List<LmsAssignment> _open = [];
  LmsAssignment? _chosen;
  PlatformFile? _file;
  DateTime? _submitAt;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _svc.listOpenAssignments(
        onStatus: (t) {
          if (mounted) setState(() => _status = t);
        },
      );
      if (!mounted) return;
      setState(() {
        _open = list;
        _loading = false;
      });
    } on LmsException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not read the LMS: $e';
        _loading = false;
      });
    }
  }

  void _choose(LmsAssignment a) {
    final now = DateTime.now();
    DateTime when;
    if (a.deadline != null) {
      when = a.deadline!.subtract(const Duration(minutes: 30));
      if (when.isBefore(now.add(const Duration(minutes: 2)))) {
        when = now.add(const Duration(minutes: 2));
      }
    } else {
      when = now.add(const Duration(hours: 1));
    }
    setState(() {
      _chosen = a;
      _submitAt = when;
    });
  }

  Future<void> _pickFile() async {
    final r = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kAllowedUploadExtensions,
    );
    if (r == null || r.files.isEmpty || r.files.first.path == null) return;
    final f = r.files.first;
    if (f.size > kMaxUploadBytes) {
      _snack('That file is larger than 15 MB.');
      return;
    }
    setState(() => _file = f);
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final base = _submitAt ?? now;
    final last = _chosen?.deadline ?? now.add(const Duration(days: 365));
    final date = await showDatePicker(
      context: context,
      initialDate: base.isBefore(now) ? now : base,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: last.isBefore(now) ? now : last,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null) return;
    setState(() {
      _submitAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _save() async {
    final a = _chosen, f = _file, t = _submitAt;
    if (a == null || f == null || t == null) return;
    setState(() => _saving = true);
    final err = await _svc.schedule(
      assignment: a,
      pickedPath: f.path!,
      pickedName: f.name,
      submitAt: t,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (err != null) {
      _snack(err);
      return;
    }
    Navigator.of(context).pop();
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _C.bg,
      appBar: AppBar(
        backgroundColor: _C.bg,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Schedule an upload',
          style: TextStyle(fontWeight: FontWeight.w800, color: _C.ink),
        ),
      ),
      body: _loading
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(
                      _status,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _C.sub),
                    ),
                  ],
                ),
              ),
            )
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _C.red),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              ),
            )
          : _form(),
    );
  }

  Widget _form() {
    if (_open.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No assignment is open for submission on the LMS right now.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _C.sub),
          ),
        ),
      );
    }
    final ready = _chosen != null && _file != null && _submitAt != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      children: [
        const Text(
          '1. Choose the assignment',
          style: TextStyle(fontWeight: FontWeight.w800, color: _C.ink),
        ),
        const SizedBox(height: 8),
        for (final a in _open)
          Card(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: identical(a, _chosen) ? _C.primary : _C.line,
                width: identical(a, _chosen) ? 2 : 1,
              ),
            ),
            child: ListTile(
              onTap: () => _choose(a),
              title: Text(
                a.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${a.courseName}\n'
                '${a.deadline != null ? 'Deadline ${formatDateTime(a.deadline!)}' : a.deadlineText}',
              ),
              isThreeLine: true,
            ),
          ),
        if (_chosen != null) ...[
          const SizedBox(height: 16),
          const Text(
            '2. Choose the file',
            style: TextStyle(fontWeight: FontWeight.w800, color: _C.ink),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickFile,
            icon: const Icon(Icons.attach_file),
            label: Text(
              _file == null
                  ? 'Pick .pdf .doc .docx .xls .xlsx .zip'
                  : '${_file!.name}  (${(_file!.size / 1024).round()} KB)',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (_file != null && sanitizeUploadName(_file!.name) != _file!.name)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Will be sent to the LMS as ${sanitizeUploadName(_file!.name)} '
                '(the LMS does not allow special symbols in file names).',
                style: const TextStyle(color: _C.sub, fontSize: 12),
              ),
            ),
          const SizedBox(height: 16),
          const Text(
            '3. Choose when to upload',
            style: TextStyle(fontWeight: FontWeight.w800, color: _C.ink),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickTime,
            icon: const Icon(Icons.schedule),
            label: Text(
              _submitAt == null
                  ? 'Pick date and time'
                  : formatDateTime(_submitAt!),
            ),
          ),
          const SizedBox(height: 22),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _C.ink,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            onPressed: ready && !_saving ? _save : null,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Schedule'),
          ),
        ],
      ],
    );
  }
}
