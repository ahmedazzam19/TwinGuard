import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lms_submission_job.dart';

/// Keeps the scheduled submissions and a private copy of each file ON THE
/// PHONE. Nothing here is sent anywhere except to the LMS itself, at upload time.
class LmsJobStore {
  static const String _key = 'lms_auto_submit_jobs_v1';

  Future<List<LmsSubmissionJob>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return [];
      return LmsSubmissionJob.decodeList(raw);
    } catch (e) {
      debugPrint('LmsJobStore.load failed: $e');
      return [];
    }
  }

  Future<void> save(List<LmsSubmissionJob> jobs) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, LmsSubmissionJob.encodeList(jobs));
    } catch (e) {
      debugPrint('LmsJobStore.save failed: $e');
    }
  }

  /// Copies the picked file into the app's own folder so it is still there
  /// at the scheduled time (picker cache files can be cleaned up by Android).
  /// Returns the path of the copy.
  Future<String> importFile({
    required String sourcePath,
    required String jobId,
    required String safeName,
  }) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/lms_uploads/$jobId');
    await dir.create(recursive: true);
    final target = File('${dir.path}/$safeName');
    await File(sourcePath).copy(target.path);
    return target.path;
  }

  /// Removes the stored copy of a file (and its folder). Never throws.
  Future<void> deleteFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
      final dir = f.parent;
      if (await dir.exists() && (await dir.list().isEmpty)) {
        await dir.delete();
      }
    } catch (e) {
      debugPrint('LmsJobStore.deleteFile failed: $e');
    }
  }
}
