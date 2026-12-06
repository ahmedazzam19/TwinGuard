import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'cms_webview_screen.dart';
import 'device_session.dart';
import 'app_shell.dart';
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

  void _showError(BuildContext context, String message) {
    if (!context.mounted) return;
    const ink = Color(0xFF14112B);
    const lime = Color(0xFFC6F432);
    const sub = Color(0xFF6B6A85);
    const red = Color(0xFFE5484D);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: red.withOpacity(0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.error_outline_rounded, color: red),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Something went wrong',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 19,
                  letterSpacing: -0.4,
                  color: ink,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(color: sub, height: 1.45, fontSize: 14),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            style: FilledButton.styleFrom(
              backgroundColor: ink,
              foregroundColor: lime,
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'OK',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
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
    );
  }
}
