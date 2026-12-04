import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'cms_headless_client.dart';
import 'cms_webview_screen.dart';
import 'device_session.dart';
import 'app_shell.dart';
import 'executive_home_screen.dart';
import 'native_cms_login_screen.dart';
import 'snapshot_store.dart';

const String kBahriaLoginPath = '/Logins/Student/Login.aspx';
const String kBahriaAttendancePath =
    '/Sys/Student/ClassAttendance/StudentWiseAttendance.aspx';

class CmsLoginScreen extends StatelessWidget {
  final String backendBaseUrl;
  final String cmsBaseUrl;
  const CmsLoginScreen({
    super.key,
    required this.backendBaseUrl,
    required this.cmsBaseUrl,
  });

  // ---- student ---------------------------------------------------------

  Future<void> _sendToBackend(
    BuildContext context,
    List<ParsedCourseRow> rows,
  ) async {
    // Save this fetch to the on-device history FIRST. It must run before the
    // token check and the backend call, because either of those can return
    // early, and the Insights tab needs a snapshot from every successful fetch.
    // (SnapshotStore.record never throws, so it cannot break the login flow.)
    await SnapshotStore().record(rows);

    final session = DeviceSession(backendBaseUrl: backendBaseUrl);
    final token = await session.loadToken();
    if (token == null) {
      _showError(
        context,
        'No device token found. Please set up the app again.',
      );
      return;
    }

    try {
      final resp = await http.post(
        Uri.parse('$backendBaseUrl/app/ingest'),
        headers: {'Content-Type': 'application/json', 'X-Device-Token': token},
        body: jsonEncode({'rows': rows.map((r) => r.toJson()).toList()}),
      );
      if (resp.statusCode != 200) {
        _showError(context, 'Could not save your data (${resp.statusCode}).');
        return;
      }
      final result = jsonDecode(resp.body) as Map<String, dynamic>;
      if (!context.mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => AppShell(
            rows: rows,
            storedCount: result['stored'] as int,
            mode: result['mode'] as String,
          ),
        ),
        (route) => false,
      );
    } catch (e) {
      _showError(context, 'Network error reaching the backend: $e');
    }
  }

  // ---- executive -------------------------------------------------------

  /// Executives have no attendance rows to upload, so nothing is sent to the
  /// backend. Go straight to the executive home screen.
  void _openExecutive(BuildContext context, CmsFetchResult result) {
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => ExecutiveHomeScreen(
          landingTitle: result.landingTitle,
          landingPath: result.landingPath,
          // `ctx` is the executive screen's own context: this login screen is
          // gone by the time the user signs out.
          onSignOut: (ctx) => Navigator.of(ctx).pushAndRemoveUntil(
            MaterialPageRoute(
              builder: (_) => CmsLoginScreen(
                backendBaseUrl: backendBaseUrl,
                cmsBaseUrl: cmsBaseUrl,
              ),
            ),
            (route) => false,
          ),
        ),
      ),
      (route) => false,
    );
  }

  void _showError(BuildContext context, String message) {
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Something went wrong'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return NativeCmsLoginScreen(
      cmsBaseUrl: cmsBaseUrl,
      loginPath: kBahriaLoginPath,
      attendancePath: kBahriaAttendancePath,
      onFetched: (rows) => _sendToBackend(context, rows),
      onFailed: (reason) => _showError(context, reason),
      onExecutiveSignedIn: (result) => _openExecutive(context, result),
    );
  }
}
