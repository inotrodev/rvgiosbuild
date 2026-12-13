import 'package:flutter/services.dart';

/// Bridge to the native Android side (see NoticeCheckWorker.kt /
/// MainActivity.kt) that actually checks `notices.master` and raises the
/// popup + sound notification.
///
/// The check itself doesn't run in Dart: WorkManager's background isolate
/// (via the `workmanager` Flutter plugin) never registers the app's other
/// plugins, so SharedPreferences/flutter_local_notifications calls silently
/// fail there — the whole notice-check now lives in native Kotlin instead,
/// scheduled every 15 minutes and reachable here for an immediate on-open
/// check. This class only mirrors the session for that native code to use.
class NoticeNotificationService {
  static const _channel = MethodChannel('com.inotro.erp/notice_worker');

  /// Mirrors the Odoo session cookie into native storage so the background
  /// worker (and the immediate check below) can authenticate without Dart.
  static Future<void> saveSession(String sessionId) async {
    try {
      await _channel.invokeMethod('saveSession', {'sessionId': sessionId});
    } catch (_) {
      // Best-effort — a failure here just means the background check won't
      // run until the next successful login/session restore.
    }
  }

  /// Clears the mirrored session on logout so the background worker stops
  /// checking (and can't notify) for a signed-out user.
  static Future<void> clearSession() async {
    try {
      await _channel.invokeMethod('clearSession');
    } catch (_) {}
  }

  /// Triggers an immediate check instead of waiting for the next periodic
  /// tick, so opening the app surfaces new notices right away.
  static Future<void> checkNow() async {
    try {
      await _channel.invokeMethod('checkNow');
    } catch (_) {}
  }
}
