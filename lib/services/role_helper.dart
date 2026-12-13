import 'package:odoo_rpc/odoo_rpc.dart';

/// Shared `student_application` group-membership checks, used both right
/// after login (to decide where to land the user) and inside the home
/// page (for role-gated sections).
class RoleHelper {
  RoleHelper._();

  static const List<String> interviewerOnlyGroup = ['group_application_interviewer'];
  static const List<String> adminOrApproverGroups = [
    'group_application_admin',
    'group_application_approver',
  ];

  /// Resolves the given `student_application` group xmlids to their record
  /// ids, then checks whether [userId] belongs to any of them.
  static Future<bool> checkInGroups(
    OdooClient client,
    int userId,
    List<String> groupNames,
  ) {
    return checkInGroupsForModule(client, userId, 'student_application', groupNames);
  }

  /// Same as [checkInGroups] but for an arbitrary module's groups, since
  /// not every group check in this app is against `student_application`
  /// (e.g. the Lunch module's own `group_lunch_manager`).
  static Future<bool> checkInGroupsForModule(
    OdooClient client,
    int userId,
    String module,
    List<String> groupNames,
  ) async {
    try {
      final groupData = await client.callKw({
        'model': 'ir.model.data',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['module', '=', module],
            ['name', 'in', groupNames],
          ],
          'fields': ['res_id'],
        },
      });

      final groupIds = groupData.map<int>((g) => g['res_id'] as int).toList();
      if (groupIds.isEmpty) return false;

      final count = await client.callKw({
        'model': 'res.users',
        'method': 'search_count',
        'args': [
          [
            ['id', '=', userId],
            ['groups_id', 'in', groupIds],
          ]
        ],
        'kwargs': {},
      });

      return (count as int) > 0;
    } catch (e) {
      print('Error checking group membership: $e');
      return false;
    }
  }

  /// A "pure" interviewer — in the interviewer group but not also an
  /// admin/approver — lands directly on the Interviewer Dashboard after
  /// login instead of the general home page.
  static Future<bool> isPureInterviewer(OdooClient client, int userId) async {
    final isInterviewer = await checkInGroups(client, userId, interviewerOnlyGroup);
    if (!isInterviewer) return false;
    final isAdminOrApprover = await checkInGroups(client, userId, adminOrApproverGroups);
    return !isAdminOrApprover;
  }

  /// Hostel admin (rector/warden) — flagged on the user's own
  /// `student.student.is_hostel_rector`, matched by login/email the same
  /// way the Complaint detail screen gates Assign/Close/Reopen.
  static Future<bool> isHostelRector(OdooClient client) async {
    try {
      final userId = client.sessionId?.userId;
      if (userId == null) return false;

      final userRows = await client.callKw({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [userId]
        ],
        'kwargs': {
          'fields': ['login', 'email']
        },
      });
      if (userRows.isEmpty) return false;
      final login = (userRows[0]['login'] ?? '').toString();
      final email = (userRows[0]['email'] ?? '').toString();
      final matchEmail = login.isNotEmpty ? login : email;
      if (matchEmail.isEmpty) return false;

      final studentRows = await client.callKw({
        'model': 'student.student',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['student_application_email_id', '=ilike', matchEmail]
          ],
          'fields': ['is_hostel_rector'],
          'limit': 1,
        },
      });
      if (studentRows.isEmpty) return false;
      return studentRows[0]['is_hostel_rector'] == true;
    } catch (e) {
      print('Error checking hostel rector status: $e');
      return false;
    }
  }

  /// Mess/Lunch admin — either the base Lunch module's manager group or
  /// the custom Lunch Coupon module's manager group.
  static Future<bool> isMessAdmin(OdooClient client, int userId) async {
    final lunchManager =
        await checkInGroupsForModule(client, userId, 'lunch', ['group_lunch_manager']);
    if (lunchManager) return true;
    return checkInGroupsForModule(
        client, userId, 'lunch_coupon', ['group_lunch_coupon_manager']);
  }
}
