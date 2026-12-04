// DeviceSession: handles the one-time registration with our backend and
// stores ONLY the resulting device_token on the phone itself, using
// shared_preferences. The CMS enrollment number and password are never
// written to disk by this app -- the enrollment number is sent once to
// /app/register (over HTTPS in production) purely so the backend can turn
// it into a pseudonym, and the password never leaves the WebView at all.
//
// Requires: shared_preferences, http (add to pubspec.yaml)

import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum ConsentMode { save, fetchOnly }

extension ConsentModeValue on ConsentMode {
  String get apiValue => this == ConsentMode.save ? 'save' : 'fetch_only';
}

class DeviceSession {
  static const _tokenKey = 'cms_device_token';
  static const _modeKey = 'cms_consent_mode';
  static const _pseudonymKey = 'cms_student_pseudonym';

  final String backendBaseUrl; // e.g. https://your-server/api
  DeviceSession({required this.backendBaseUrl});

  /// Returns the stored token, or null if this phone has never registered.
  Future<String?> loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  Future<ConsentMode?> loadConsentMode() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_modeKey);
    if (raw == 'save') return ConsentMode.save;
    if (raw == 'fetch_only') return ConsentMode.fetchOnly;
    return null;
  }

  Future<String?> loadPseudonym() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_pseudonymKey);
  }

  /// Registers this phone once. [enrollment] is sent to the backend ONLY so
  /// it can be turned into a pseudonym; it is never written to this phone's
  /// storage, and the backend's own design (see pseudonym.py) never stores
  /// it in plain text either.
  Future<void> register({
    required String enrollment,
    required ConsentMode mode,
  }) async {
    final resp = await http.post(
      Uri.parse('$backendBaseUrl/app/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'enrollment': enrollment,
        'consent_mode': mode.apiValue,
      }),
    );
    if (resp.statusCode != 200) {
      throw Exception('Registration failed (${resp.statusCode}): ${resp.body}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, data['device_token'] as String);
    await prefs.setString(_modeKey, mode.apiValue);
    await prefs.setString(_pseudonymKey, data['student_pseudonym'] as String);
  }

  /// Switching consent mode later (e.g. the student changes their mind in
  /// Settings) re-registers the device under the new mode. This issues a
  /// fresh token rather than mutating the old one, so a leaked old token
  /// from "save" mode cannot later be reused once the student has switched
  /// to "fetch only".
  Future<void> changeConsentMode({
    required String enrollment,
    required ConsentMode newMode,
  }) =>
      register(enrollment: enrollment, mode: newMode);

  Future<void> forgetDevice() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_modeKey);
    await prefs.remove(_pseudonymKey);
  }
}
