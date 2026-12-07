import 'dart:async' show TimeoutException;

import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:flutter/material.dart';

import 'cms_headless_client.dart';
import 'cms_data_store.dart';
import 'lms_credentials.dart';
import 'cms_webview_screen.dart'
    show ParsedCourseRow; // reuse the existing data model

// ---- design tokens (UI only) -------------------------------------------------
class _C {
  static const bg = Color(0xFFF5F4FB);
  static const ink = Color(0xFF14112B);
  static const inkSoft = Color(0xFF2E2470);
  static const sub = Color(0xFF6B6A85);
  static const line = Color(0xFFE8E6F4);
  static const chip = Color(0xFFEFEDFB);
  static const primary = Color(0xFF6D5EF5);
  static const lime = Color(0xFFC6F432);
  static const red = Color(0xFFE5484D);
}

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

  /// What the invisible browser is doing right now (shown while signing in).
  String? _status;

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
      _status = 'Opening the CMS...';
    });

    try {
      final result =
          await CmsHeadlessClient(
                cmsBaseUrl: widget.cmsBaseUrl,
                loginPath: widget.loginPath,
                attendancePath: widget.attendancePath,
                executiveLoginPath: widget.executiveLoginPath,
              )
              .fetchAttendance(
                enrollment: id,
                password: password,
                campus: role == CmsRole.student ? _selectedCampus.value : null,
                account: role,
                onStatus: (text) {
                  if (mounted) setState(() => _status = text);
                },
              )
              // Last-resort safety net: the spinner can never run forever.
              .timeout(const Duration(seconds: 200));

      if (!mounted) return;
      setState(() {
        _signingIn = false;
        _status = null;
      });

      if (kDebugMode && result.debugInfo.isNotEmpty) {
        debugPrint('CMS login debug: ${result.debugInfo}');
      }

      if (result.ok) {
        if (role == CmsRole.executive) {
          widget.onExecutiveSignedIn?.call(result);
        } else {
          // Kept in memory only (never on disk) so the auto-submit feature
          // can sign in again at the scheduled time.
          LmsCredentialVault.instance.remember(
            enrollment: id,
            password: password,
            campus: _selectedCampus.value,
          );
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
        _status = null;
        _error = e is TimeoutException
            ? 'The CMS did not respond in time. Check your connection and try again.'
            : 'Could not reach the CMS: $e';
      });
    }
  }

  // ---- UI helpers ------------------------------------------------------------

  InputDecoration _dec({
    required String label,
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide(color: c, width: w),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      labelStyle: const TextStyle(color: _C.sub, fontWeight: FontWeight.w600),
      floatingLabelStyle: const TextStyle(
        color: _C.primary,
        fontWeight: FontWeight.w800,
      ),
      hintStyle: TextStyle(color: _C.sub.withOpacity(0.6)),
      prefixIcon: Icon(icon, color: _C.sub, size: 22),
      suffixIcon: suffix,
      border: border(_C.line),
      enabledBorder: border(_C.line),
      disabledBorder: border(_C.line),
      focusedBorder: border(_C.primary, 1.8),
    );
  }

  Widget _roleSwitch() {
    Widget item(CmsRole role, String label, IconData icon) {
      final on = _role == role;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _signingIn ? null : () => _switchRole(role),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: BoxDecoration(
              color: on ? _C.ink : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: on ? _C.lime : _C.sub),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: on ? Colors.white : _C.sub,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _C.chip,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          item(CmsRole.student, 'Student', Icons.school_outlined),
          item(CmsRole.executive, 'Executive', Icons.business_center_outlined),
        ],
      ),
    );
  }

  Widget _hero(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_C.ink, _C.inkSoft],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -60,
            top: -40,
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _C.lime.withOpacity(0.10),
              ),
            ),
          ),
          Positioned(
            left: -50,
            bottom: 10,
            child: Container(
              width: 130,
              height: 130,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withOpacity(0.07),
                  width: 14,
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(26, topInset + 30, 26, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: _C.lime,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: _C.lime.withOpacity(0.35),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Icon(
                        _isExecutive
                            ? Icons.business_center_rounded
                            : Icons.school_rounded,
                        color: _C.ink,
                        size: 30,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      _isExecutive ? 'Executive sign in' : 'Sign in to CMS',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _isExecutive
                          ? 'The email and password you use for the CMS executive portal.'
                          : 'The same ones you use to sign in to CMS.',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.7),
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 34),
              // curved edge that blends the hero into the form area
              Container(
                height: 30,
                decoration: const BoxDecoration(
                  color: _C.bg,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showSwitch = widget.onExecutiveSignedIn != null;
    return Scaffold(
      backgroundColor: _C.bg,
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _hero(context),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showSwitch) ...[
                    _roleSwitch(),
                    const SizedBox(height: 20),
                  ],
                  TextField(
                    controller: _idController,
                    enabled: !_signingIn,
                    keyboardType: _isExecutive
                        ? TextInputType.emailAddress
                        : TextInputType.text,
                    autocorrect: false,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _C.ink,
                    ),
                    decoration: _dec(
                      label: _isExecutive ? 'Email' : 'Enrollment',
                      hint: _isExecutive
                          ? 'someone@example.com'
                          : 'XX-XXXXXX-XXX',
                      icon: _isExecutive
                          ? Icons.email_outlined
                          : Icons.badge_outlined,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _passwordController,
                    enabled: !_signingIn,
                    obscureText: !_passwordVisible,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _C.ink,
                    ),
                    decoration: _dec(
                      label: 'CMS password',
                      hint: 'Your portal password',
                      icon: Icons.lock_outline,
                      suffix: IconButton(
                        icon: Icon(
                          _passwordVisible
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          color: _C.sub,
                        ),
                        onPressed: () => setState(
                          () => _passwordVisible = !_passwordVisible,
                        ),
                      ),
                    ),
                  ),
                  if (!_isExecutive) ...[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<Campus>(
                      initialValue: _selectedCampus,
                      isExpanded: true,
                      borderRadius: BorderRadius.circular(18),
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: _C.primary,
                      ),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _C.ink,
                        fontSize: 15,
                      ),
                      decoration: _dec(
                        label: 'Campus',
                        hint: '',
                        icon: Icons.account_balance_outlined,
                      ),
                      items: kBahriaCampuses
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(c.label),
                            ),
                          )
                          .toList(),
                      onChanged: _signingIn
                          ? null
                          : (c) {
                              if (c != null) {
                                setState(() => _selectedCampus = c);
                              }
                            },
                    ),
                  ],
                  const SizedBox(height: 22),
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _C.red.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _C.red.withOpacity(0.25)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: _C.red,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _error!,
                              style: const TextStyle(
                                color: _C.red,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  SizedBox(
                    height: 56,
                    child: FilledButton(
                      onPressed: _signingIn ? null : _signIn,
                      style: FilledButton.styleFrom(
                        backgroundColor: _C.ink,
                        foregroundColor: _C.lime,
                        disabledBackgroundColor: _C.ink.withOpacity(0.85),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      child: _signingIn
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: _C.lime,
                              ),
                            )
                          : const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Sign in',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                                SizedBox(width: 8),
                                Icon(Icons.arrow_forward_rounded, size: 20),
                              ],
                            ),
                    ),
                  ),
                  if (_signingIn && _status != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: _C.chip,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _status!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: _C.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 22),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.shield_outlined, size: 15, color: _C.sub),
                      SizedBox(width: 6),
                      Text(
                        'Stored on this phone, sent only to Bahria.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _C.sub, fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
