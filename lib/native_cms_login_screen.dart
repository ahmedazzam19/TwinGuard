import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:flutter/material.dart';

import 'cms_headless_client.dart';
import 'cms_data_store.dart';
import 'cms_webview_screen.dart'
    show ParsedCourseRow; // reuse the existing data model

class Campus {
  final String label;
  final String value;
  const Campus(this.label, this.value);
}

// Pulled directly from the real login page's <select> options.
const List<Campus> kBahriaCampuses = [
  Campus('Islamabad E-8 Campus', '1'),
  Campus('Karachi Campus', '2'),
  Campus('Lahore Campus', '3'),
  Campus('Islamabad H-11 Campus', '9'),
  Campus('Health Sciences Campus (Islamabad)', '12'),
  Campus('Health Sciences Campus (Karachi)', '6'),
];

class NativeCmsLoginScreen extends StatefulWidget {
  final String cmsBaseUrl; // e.g. https://cms.bahria.edu.pk
  final String loginPath; // student login, e.g. /Logins/Student/Login.aspx
  final String
  attendancePath; // e.g. /Sys/Student/ClassAttendance/StudentWiseAttendance.aspx

  /// Executive login page. Defaults to the real one.
  final String executiveLoginPath;

  final void Function(List<ParsedCourseRow> rows) onFetched;
  final void Function(String reason) onFailed;

  /// Called after a successful EXECUTIVE sign-in. If this is null, the
  /// Student / Executive switch is hidden and only students can sign in.
  final void Function(CmsFetchResult result)? onExecutiveSignedIn;

  const NativeCmsLoginScreen({
    super.key,
    required this.cmsBaseUrl,
    required this.loginPath,
    required this.attendancePath,
    required this.onFetched,
    required this.onFailed,
    this.executiveLoginPath = kBahriaExecutiveLoginPath,
    this.onExecutiveSignedIn,
  });

  @override
  State<NativeCmsLoginScreen> createState() => _NativeCmsLoginScreenState();
}

class _NativeCmsLoginScreenState extends State<NativeCmsLoginScreen> {
  // Used for the enrollment number (student) or the email (executive).
  final _idController = TextEditingController();
  final _passwordController = TextEditingController();
  Campus _selectedCampus = kBahriaCampuses.first;
  CmsRole _role = CmsRole.student;
  bool _passwordVisible = false;
  bool _signingIn = false;
  String? _error;

  bool get _isExecutive => _role == CmsRole.executive;

  @override
  void dispose() {
    _idController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _switchRole(CmsRole role) {
    if (role == _role) return;
    setState(() {
      _role = role;
      _idController.clear();
      _passwordController.clear();
      _error = null;
    });
  }

  Future<void> _signIn() async {
    final id = _idController.text.trim();
    final password = _passwordController.text;

    if (id.isEmpty || password.isEmpty) {
      setState(
        () => _error = _isExecutive
            ? 'Enter your email address and password.'
            : 'Enter your enrollment number and password.',
      );
      return;
    }

    // Clear the on-screen password field now that we hold it in a local
    // variable. It is only used for the single login attempt below.
    _passwordController.clear();

    final role = _role;
    setState(() {
      _signingIn = true;
      _error = null;
    });

    try {
      // Logs in on the real CMS page inside an invisible WebView (no widget in
      // this screen's tree, so nothing can overlap the UI). Students also get
      // their attendance, timetable and results read in the same session.
      final result =
          await CmsHeadlessClient(
            cmsBaseUrl: widget.cmsBaseUrl,
            loginPath: widget.loginPath,
            attendancePath: widget.attendancePath,
            executiveLoginPath: widget.executiveLoginPath,
          ).fetchAttendance(
            enrollment: id,
            password: password,
            campus: role == CmsRole.student ? _selectedCampus.value : null,
            account: role,
          );

      if (!mounted) return;
      setState(() => _signingIn = false);

      if (kDebugMode && result.debugInfo.isNotEmpty) {
        debugPrint('CMS login debug: ${result.debugInfo}');
      }

      if (result.ok) {
        if (role == CmsRole.executive) {
          widget.onExecutiveSignedIn?.call(result);
        } else {
          // Save the timetable and results (when the CMS returned them)
          // BEFORE the app opens, so the Schedule and CGPA tabs have data.
          await CmsDataStore().saveExtras(
            timetableJson: result.timetableJson,
            resultsJson: result.resultsJson,
          );
          if (!mounted) return;
          widget.onFetched(result.rows);
        }
      } else if (result.status == CmsFetchStatus.badCredentials) {
        setState(() {
          _error = (kDebugMode && result.debugInfo.isNotEmpty)
              ? '${result.message}\n\n[debug] ${result.debugInfo}'
              : result.message;
        });
      } else {
        widget.onFailed(result.message);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _error = 'Could not reach the CMS: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final showSwitch = widget.onExecutiveSignedIn != null;
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(title: const Text('Sign in to CMS'), elevation: 0),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            if (showSwitch) ...[
              SegmentedButton<CmsRole>(
                segments: const [
                  ButtonSegment<CmsRole>(
                    value: CmsRole.student,
                    label: Text('Student'),
                    icon: Icon(Icons.school_outlined),
                  ),
                  ButtonSegment<CmsRole>(
                    value: CmsRole.executive,
                    label: Text('Executive'),
                    icon: Icon(Icons.business_center_outlined),
                  ),
                ],
                selected: {_role},
                onSelectionChanged: _signingIn
                    ? null
                    : (s) => _switchRole(s.first),
              ),
              const SizedBox(height: 24),
            ],
            Icon(
              _isExecutive
                  ? Icons.business_center_outlined
                  : Icons.lock_outline,
              size: 56,
            ),
            const SizedBox(height: 16),
            Text(
              _isExecutive ? 'Executive sign in' : 'Your portal details',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            Text(
              _isExecutive
                  ? 'The email and password you use for the CMS executive portal.'
                  : 'The same ones you use to sign in to CMS.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 32),
            TextField(
              controller: _idController,
              enabled: !_signingIn,
              keyboardType: _isExecutive
                  ? TextInputType.emailAddress
                  : TextInputType.text,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: _isExecutive ? 'Email' : 'Enrollment',
                hintText: _isExecutive
                    ? 'someone@example.com'
                    : 'XX-XXXXXX-XXX',
                prefixIcon: Icon(
                  _isExecutive ? Icons.email_outlined : Icons.badge_outlined,
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _passwordController,
              enabled: !_signingIn,
              obscureText: !_passwordVisible,
              decoration: InputDecoration(
                labelText: 'CMS password',
                hintText: 'Your portal password',
                prefixIcon: const Icon(Icons.lock_outline),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(
                    _passwordVisible ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _passwordVisible = !_passwordVisible),
                ),
              ),
            ),
            if (!_isExecutive) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<Campus>(
                initialValue: _selectedCampus,
                decoration: const InputDecoration(
                  labelText: 'Campus',
                  prefixIcon: Icon(Icons.account_balance_outlined),
                  border: OutlineInputBorder(),
                ),
                items: kBahriaCampuses
                    .map(
                      (c) => DropdownMenuItem(value: c, child: Text(c.label)),
                    )
                    .toList(),
                onChanged: _signingIn
                    ? null
                    : (c) {
                        if (c != null) setState(() => _selectedCampus = c);
                      },
              ),
            ],
            const SizedBox(height: 24),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            FilledButton(
              onPressed: _signingIn ? null : _signIn,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _signingIn
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Sign in'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Stored on this phone, sent only to Bahria.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
