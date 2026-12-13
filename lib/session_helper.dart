import 'dart:convert';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SessionHelper {
  static Future<void> storeSession(OdooSession session, int userId) async {
    final prefs = await SharedPreferences.getInstance();
    prefs.setString('odoo_session', jsonEncode(session.toJson()));
    prefs.setInt('user_id', userId);
  }

  static Future<OdooSession?> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final sessionString = prefs.getString('odoo_session');
    if (sessionString != null) {
      return OdooSession.fromJson(jsonDecode(sessionString));
    }
    return null;
  }

  static Future<int?> getUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('user_id');
  }

  static Future<void> storeStudentId(int studentId) async {
    final prefs = await SharedPreferences.getInstance();
    prefs.setInt('student_id', studentId);
  }

  static Future<int?> getStudentId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('student_id');
  }

  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    prefs.remove('odoo_session');
    prefs.remove('user_id');
    prefs.remove('student_id'); // Optional: Clear student ID if used
  }
}
