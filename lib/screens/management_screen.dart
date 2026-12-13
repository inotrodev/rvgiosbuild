import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/analytics_dashboard.dart';
import 'package:untitled/screens/claim_reimbursement.dart';
import 'package:untitled/screens/complaint_dashboard.dart';
import 'package:untitled/screens/flapgate_summary.dart';
import 'package:untitled/screens/hostel_seat_map.dart';
import 'package:untitled/screens/leave_dashboard.dart';
import 'package:untitled/screens/management_emergency.dart';
import 'package:untitled/screens/management_profile.dart';
import 'package:untitled/screens/membership_dashboard.dart';
import 'package:untitled/screens/room_management.dart';
import 'package:untitled/screens/student_room_report.dart';
import 'package:untitled/screens/whatsapp_bulk_send.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Management module home — Profile, Reports, the Complaint / Leave /
/// Membership dashboards, Room Management and Emergency Contacts.
///
/// Gated by the caller (shown only to hostel admins and application
/// admins/approvers); this screen itself doesn't re-check access.
class ManagementScreen extends StatelessWidget {
  final OdooClient client;

  const ManagementScreen({Key? key, required this.client}) : super(key: key);

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final items = <_ManagementItem>[
      _ManagementItem('Profile', 'Your account details', Icons.person_outline,
          const [Color(0xFF35B4EA), Color(0xFF1D7FC4)],
          () => _open(context, ManagementProfileScreen(client: client))),
      _ManagementItem('ERP Dashboards', 'Charts & analytics for all reports', Icons.insights_outlined,
          const [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
          () => _open(context, ErpReportsHubScreen(client: client))),
      _ManagementItem('Reports', 'All reports in one place', Icons.assessment_outlined,
          const [Color(0xFF6C3EC9), Color(0xFF34206B)],
          () => _open(context, ManagementReportsScreen(client: client))),
      _ManagementItem('Complaint Dashboard', 'Status & type breakdown', Icons.report_problem_outlined,
          const [Color(0xFFEF5350), Color(0xFFC62828)],
          () => _open(context, ComplaintDashboardScreen(client: client))),
      _ManagementItem('Leave Dashboard', 'On leave, upcoming & past', Icons.assignment_outlined,
          const [Color(0xFFF59E0B), Color(0xFFB45309)],
          () => _open(context, LeaveDashboardScreen(client: client))),
      _ManagementItem('Membership Dashboard', 'Members by status', Icons.card_membership_outlined,
          const [Color(0xFF34D399), Color(0xFF059669)],
          () => _open(context, MembershipDashboardScreen(client: client))),
      _ManagementItem('Room Management', 'Floor reports, layout & moves', Icons.meeting_room_outlined,
          const [Color(0xFF3E5A78), Color(0xFF14304D)],
          () => _open(context, RoomManagementScreen(client: client))),
      _ManagementItem('Claim Approvals', 'Review & pay travel claims', Icons.request_quote_outlined,
          const [Color(0xFFF59E0B), Color(0xFFB45309)],
          () => _open(context, ClaimReimbursementScreen(client: client))),
      _ManagementItem('WhatsApp Bulk Send', 'Send PDFs to students', Icons.send_outlined,
          const [Color(0xFF25D366), Color(0xFF128C7E)],
          () => _open(context, WhatsappBulkSendScreen(client: client))),
      _ManagementItem('Emergency Contacts', 'Tap a number to call', Icons.emergency_outlined,
          const [Color(0xFFFF7043), Color(0xFFD84315)],
          () => _open(context, const ManagementEmergencyScreen())),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Management')),
      body: AppScreenBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            const AppSectionBanner(
              title: 'Management',
              icon: Icons.admin_panel_settings_outlined,
              margin: EdgeInsets.only(top: 8, bottom: 16),
            ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.95,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) => _ManagementTile(item: items[i]),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManagementItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;

  const _ManagementItem(this.title, this.subtitle, this.icon, this.colors, this.onTap);
}

class _ManagementTile extends StatelessWidget {
  final _ManagementItem item;

  const _ManagementTile({required this.item});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: item.onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: item.colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
                color: item.colors.last.withOpacity(0.30),
                blurRadius: 12,
                offset: const Offset(0, 6)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration:
                  BoxDecoration(color: Colors.white.withOpacity(0.22), shape: BoxShape.circle),
              child: Icon(item.icon, color: Colors.white, size: 22),
            ),
            const Spacer(),
            Text(item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.15)),
            const SizedBox(height: 4),
            Text(item.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white70)),
          ],
        ),
      ),
    );
  }
}

/// Management → Reports: every report as a tappable row.
class ManagementReportsScreen extends StatelessWidget {
  final OdooClient client;

  const ManagementReportsScreen({Key? key, required this.client}) : super(key: key);

  Widget _row(BuildContext context, String title, String subtitle, IconData icon, Color color,
      Widget screen) {
    return AppCard(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(color: color.withOpacity(0.14), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: AppScreenBackground(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const AppSectionBanner(title: 'Reports', icon: Icons.assessment_outlined),
            _row(context, 'ERP Report Dashboards',
                'Students, Blazer, PCSDC, KYC, Donor, Membership & more with charts',
                Icons.insights_outlined, const Color(0xFF6C3EC9),
                ErpReportsHubScreen(client: client)),
            _row(context, 'Students Room Report', 'Room allotment, vacancy & moving students',
                Icons.meeting_room_outlined, const Color(0xFFF5A623),
                StudentRoomReportScreen(client: client)),
            _row(context, 'Floor-wise Room Report', 'Rooms, students & vacancy per floor',
                Icons.layers_outlined, const Color(0xFF3B82F6),
                RoomManagementScreen(client: client)),
            _row(context, 'Hostel Seat Map', 'Vacant vs occupied seats, hostel & floor wise',
                Icons.event_seat_outlined, const Color(0xFF10B981),
                HostelSeatMapScreen(client: client)),
            _row(context, 'Complaint Report', 'Complaints by status and type',
                Icons.report_problem_outlined, const Color(0xFFEF5350),
                ComplaintDashboardScreen(client: client)),
            _row(context, 'Leave Report', 'Who is on leave, upcoming & past',
                Icons.assignment_outlined, const Color(0xFFF59E0B),
                LeaveDashboardScreen(client: client)),
            _row(context, 'Membership Report', 'Members by status and plan',
                Icons.card_membership_outlined, const Color(0xFF059669),
                MembershipDashboardScreen(client: client)),
            _row(context, 'In/Out Hostel Report', 'Gate swipe log with student, hostel & room',
                Icons.door_sliding_outlined, const Color(0xFF3E5A78),
                FlapgateSummaryScreen(client: client)),
          ],
        ),
      ),
    );
  }
}
