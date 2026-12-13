import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/claim_reimbursement.dart';
import 'package:untitled/screens/eventregistration.dart';
import 'package:untitled/screens/leave.dart';
import 'package:untitled/screens/complaintlist.dart';
import 'package:untitled/screens/mytransactions.dart';
import 'package:untitled/screens/profile.dart';
import 'package:untitled/screens/mess.dart';
import 'package:untitled/screens/mess_admin.dart';
import 'package:untitled/screens/flapgate_summary.dart';
import 'package:untitled/screens/NoticeList.dart';
import 'package:untitled/screens/admission_dashboard.dart';
import 'package:untitled/screens/interviewer_dashboard.dart';
import 'package:untitled/screens/interview_summary.dart';
import 'package:untitled/screens/student_room_report.dart';
import 'package:untitled/screens/management_screen.dart';
import 'package:untitled/services/emergency_call.dart';
import 'package:untitled/services/notice_notification_service.dart';
import 'package:untitled/services/role_helper.dart';
import 'session_helper.dart';
import 'theme/app_colors.dart';
import 'widgets/app_widgets.dart';

class HomePage extends StatefulWidget {
  final OdooClient client;

  const HomePage({Key? key, required this.client}) : super(key: key);

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late OdooClient orpc;
  late Future<Map<String, dynamic>?> _userDetailsFuture;
  late Future<bool> _isAdmissionAdminFuture;
  late Future<bool> _isInterviewerFuture;
  late Future<bool> _isPureInterviewerFuture;
  late Future<bool> _hasDueInvoicesFuture;
  late Future<bool> _isMessAdminFuture;
  late Future<bool> _isManagementFuture;
  late Future<String?> _claimStatusFuture;

  // Odoo groups (student_application module) that gate admin-only fields
  // and buttons on the application form itself — membership in any of
  // these unlocks the Admission Dashboard here too.
  static const List<String> _admissionAdminGroups = [
    'group_application_admin',
    'group_application_approver',
    'group_application_interviewer',
  ];

  // The Interviewer Dashboard is more specialized — only interviewers (and
  // admins, who should see everything) get it.
  static const List<String> _interviewerGroups = [
    'group_application_interviewer',
    'group_application_admin',
  ];

  static const List<String> _interviewerOnlyGroup = ['group_application_interviewer'];
  static const List<String> _adminOrApproverGroups = [
    'group_application_admin',
    'group_application_approver',
  ];

  @override
  void initState() {
    super.initState();
    orpc = widget.client;
    _userDetailsFuture = _fetchUserDetails();
    _isAdmissionAdminFuture = _checkInGroups(_admissionAdminGroups);
    _isInterviewerFuture = _checkInGroups(_interviewerGroups);
    _isPureInterviewerFuture = _checkPureInterviewer();
    _hasDueInvoicesFuture = _checkHasDueInvoices();
    _isMessAdminFuture = _checkMessAdmin();
    _isManagementFuture = _checkManagement();
    _claimStatusFuture = _fetchClaimStatus();
  }

  /// Status of the student's most recently updated reimbursement claim, for
  /// the Claims tile. Null when there is none (or the module isn't there).
  Future<String?> _fetchClaimStatus() async {
    try {
      final userId = orpc.sessionId?.userId;
      if (userId == null) return null;
      final rows = await orpc.callKw({
        'model': kClaimModel,
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['create_uid', '=', userId]
          ],
          'fields': ['state'],
          'order': 'write_date desc',
          'limit': 1,
        },
      });
      if ((rows as List).isEmpty) return null;
      return rows.first['state']?.toString();
    } catch (e) {
      print('Error fetching claim status: $e');
      return null;
    }
  }

  /// Management module — hostel admins (rector flag) and application
  /// admins/approvers. Not plain interviewers, who are external to the
  /// hostel.
  Future<bool> _checkManagement() async {
    if (await RoleHelper.isHostelRector(orpc)) return true;
    return _checkInGroups(_adminOrApproverGroups);
  }

  /// Mess admin section (Today's Orders, student wallet/token lookup,
  /// menu management, reports) — gated on the Lunch module's own
  /// permission groups, not the student_application ones.
  Future<bool> _checkMessAdmin() async {
    final userId = await SessionHelper.getUserId();
    if (userId == null) return false;
    return RoleHelper.isMessAdmin(orpc, userId);
  }

  /// Whether the logged-in student has any posted invoice that isn't
  /// fully paid — drives the "DUE" badge on the Payments tile. Mirrors
  /// the partner-matching and domain used by [MyTransactionsScreen].
  Future<bool> _checkHasDueInvoices() async {
    try {
      final userId = orpc.sessionId?.userId;
      if (userId == null) return false;

      final userResponse = await orpc.callKw({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [userId]
        ],
        'kwargs': {'fields': ['partner_id']},
      });
      if (userResponse.isEmpty || userResponse[0]['partner_id'] == false) return false;
      final partnerId = (userResponse[0]['partner_id'] as List)[0];

      final count = await orpc.callKw({
        'model': 'account.move',
        'method': 'search_count',
        'args': [
          [
            ['partner_id', '=', partnerId],
            ['type', 'in', ['out_invoice', 'out_refund', 'out_receipt']],
            ['state', '=', 'posted'],
            ['invoice_payment_state', 'not in', ['paid', 'in_payment']],
          ]
        ],
        'kwargs': {},
      });
      return (count as int) > 0;
    } catch (e) {
      print('Error checking due invoices: $e');
      return false;
    }
  }

  /// A "pure" interviewer — in the interviewer group but not also an
  /// admin/approver — gets a stripped-down home page with just the
  /// Admission and Interviewer Dashboard tiles, since the rest of the app
  /// (Leave, Mess, Complaints, etc.) is for hostel residents, not
  /// interview-committee members who don't live there.
  Future<bool> _checkPureInterviewer() async {
    final isInterviewer = await _checkInGroups(_interviewerOnlyGroup);
    if (!isInterviewer) return false;
    final isAdminOrApprover = await _checkInGroups(_adminOrApproverGroups);
    return !isAdminOrApprover;
  }

  Future<Map<String, dynamic>?> _fetchUserDetails() async {
    try {
      final userId = await SessionHelper.getUserId();
      if (userId == null) return null;

      final response = await orpc.callKw({
        'model': 'res.users',
        'method': 'read',
        'args': [[userId]],
        'kwargs': {'fields': ['name', 'email']},
      });

      return response.isNotEmpty ? response[0] : null;
    } catch (e) {
      print('Error fetching user details: $e');
      return null;
    }
  }

  /// Resolves the given `student_application` group xmlids to their record
  /// ids, then checks whether the logged-in user belongs to any of them.
  Future<bool> _checkInGroups(List<String> groupNames) async {
    try {
      final userId = await SessionHelper.getUserId();
      if (userId == null) return false;

      final groupData = await orpc.callKw({
        'model': 'ir.model.data',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['module', '=', 'student_application'],
            ['name', 'in', groupNames],
          ],
          'fields': ['res_id'],
        },
      });

      final groupIds = groupData.map<int>((g) => g['res_id'] as int).toList();
      if (groupIds.isEmpty) return false;

      final count = await orpc.callKw({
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

  /// Purely presentational — a time-of-day greeting for the header card.
  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  Widget buildUserInfo(Map<String, dynamic> user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 26,
          backgroundColor: Colors.white,
          child: Text(
            (user['name'] ?? '?').toString().isNotEmpty
                ? (user['name'] as String).trim()[0].toUpperCase()
                : '?',
            style: const TextStyle(
              color: AppColors.primary,
              fontWeight: FontWeight.w800,
              fontSize: 20,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(user['name'] ?? 'N/A',
            style: const TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(user['email'] ?? 'N/A',
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
      ],
    );
  }

  Future<void> _logout() async {
    await SessionHelper.clearSession();
    await NoticeNotificationService.clearSession();
    Navigator.pushReplacementNamed(context, '/');
  }

  /// A soft blurred colour circle — purely decorative background depth,
  /// not a photo, so it adds colour without the clutter/loading cost of
  /// a real image.
  Widget _bgBlob(double size, Color color) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isPureInterviewerFuture,
      builder: (context, pureInterviewerSnapshot) {
        if (pureInterviewerSnapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final isPureInterviewer = pureInterviewerSnapshot.data == true;

        return Scaffold(
          appBar: AppBar(
            title: Text(isPureInterviewer ? 'RVG Interviewer' : 'RVG Hostel'),
            actions: [
              IconButton(
                tooltip: 'My Profile',
                icon: const Icon(Icons.person_outline),
                onPressed: () {
                  Navigator.push(context,
                      MaterialPageRoute(builder: (_) => ProfileScreen(client: orpc)));
                },
              ),
            ],
          ),
          drawer: Drawer(
            child: ListView(
              padding: EdgeInsets.zero,
              children: <Widget>[
                FutureBuilder<Map<String, dynamic>?>(
                  future: _userDetailsFuture,
                  builder: (context, snapshot) {
                    return DrawerHeader(
                      decoration: const BoxDecoration(
                        gradient: AppColors.headerGradient,
                      ),
                      child: snapshot.connectionState == ConnectionState.waiting
                          ? const Center(
                              child: CircularProgressIndicator(color: Colors.white))
                          : snapshot.hasError
                              ? const Center(
                                  child: Text('Error loading user',
                                      style: TextStyle(color: Colors.white)))
                              : snapshot.hasData && snapshot.data != null
                                  ? buildUserInfo(snapshot.data!)
                                  : const Center(
                                      child: Text('No user details found',
                                          style: TextStyle(color: Colors.white))),
                    );
                  },
                ),
                if (isPureInterviewer)
                  ..._buildInterviewerOnlyDrawerItems()
                else
                  ..._buildFullDrawerItems(),
                const Divider(),
                _drawerItem(Icons.logout, 'Logout', AppColors.textSecondary, () {
                  Navigator.pop(context);
                  _logout();
                }),
              ],
            ),
          ),
          body: AppScreenBackground(
            child: SafeArea(
              child: Stack(
                children: [
                  // Soft, purely decorative colour blobs behind the
                  // content — no photos, just a bit of colour depth so
                  // the page doesn't read as flat white behind the vivid
                  // tiles.
                  Positioned(
                    top: -60,
                    right: -60,
                    child: _bgBlob(200, AppColors.primary.withOpacity(0.10)),
                  ),
                  Positioned(
                    top: 220,
                    left: -80,
                    child: _bgBlob(180, const Color(0xFFF59E0B).withOpacity(0.08)),
                  ),
                  Positioned(
                    bottom: 40,
                    right: -70,
                    child: _bgBlob(220, const Color(0xFF34D399).withOpacity(0.08)),
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      // No side branding image on wide screens any more — just
                      // one responsive column, capped at a reasonable reading
                      // width so it doesn't stretch edge-to-edge on an ultra
                      // wide monitor, but otherwise free to use the available
                      // width. Tile grids inside (see [_responsiveGrid]) pick
                      // their own column count from that width, so tiles stay
                      // a sensible, consistent size on any screen instead of
                      // being capped to a fixed 2-column mobile layout.
                      final maxContentWidth = constraints.maxWidth > 1100 ? 1100.0 : constraints.maxWidth;
                      return Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: maxContentWidth),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: isPureInterviewer
                                  ? _buildInterviewerOnlyBodyChildren()
                                  : _buildFullBodyChildren(),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildFullDrawerItems() {
    return [
            FutureBuilder<bool>(
              future: _isManagementFuture,
              builder: (context, snapshot) {
                if (snapshot.data != true) return const SizedBox.shrink();
                return _drawerItem(
                    Icons.admin_panel_settings_outlined, 'Management', AppColors.navy, () {
                  Navigator.pop(context);
                  Navigator.push(context,
                      MaterialPageRoute(builder: (_) => ManagementScreen(client: orpc)));
                });
              },
            ),
            _drawerItem(Icons.assignment_outlined, 'Leave', AppColors.primary, () {
              Navigator.pop(context);
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => LeaveScreen(client: orpc)));
            }),
            _drawerItem(Icons.door_sliding_outlined, 'In/Out Hostel', AppColors.navy, () {
              Navigator.pop(context);
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => FlapgateSummaryScreen(client: orpc)));
            }),
            _drawerItem(Icons.request_quote_outlined, 'Claim Reimbursement', AppColors.warning, () {
              Navigator.pop(context);
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => ClaimReimbursementScreen(client: orpc)));
            }),
            _drawerItem(Icons.campaign_outlined, 'Notices', AppColors.warning, () {
              Navigator.pop(context);
              Navigator.push(
                  context, MaterialPageRoute(builder: (_) => NoticeList(client: orpc)));
            }),
            _drawerItem(Icons.report_problem_outlined, 'Complaint', AppColors.danger, () {
              Navigator.pop(context);
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => ComplaintList(client: orpc)));
            }),
            _drawerItem(
                Icons.event_available_outlined, 'Event Registrations', AppColors.success, () {
              Navigator.pop(context);
              Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => EventRegistrationScreen(client: orpc)));
            }),
            _drawerItem(Icons.receipt_long_outlined, 'Payments', AppColors.navy, () {
              Navigator.pop(context);
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => MyTransactionsScreen(client: orpc)));
            }),
            _drawerItem(Icons.person_outline, 'My Profile', AppColors.primaryDark, () {
              Navigator.pop(context);
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => ProfileScreen(client: orpc)));
            }),
            _drawerItem(Icons.restaurant_outlined, 'Mess', AppColors.success, () {
              Navigator.pop(context);
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => MessScreen(client: orpc)));
            }),
            FutureBuilder<bool>(
              future: _isAdmissionAdminFuture,
              builder: (context, snapshot) {
                if (snapshot.data != true) return const SizedBox.shrink();
                return _drawerItem(Icons.dashboard_customize_outlined, 'Admission Dashboard',
                    AppColors.navy, () {
                  Navigator.pop(context);
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => AdmissionDashboardScreen(client: orpc)));
                });
              },
            ),
            FutureBuilder<bool>(
              future: _isInterviewerFuture,
              builder: (context, snapshot) {
                if (snapshot.data != true) return const SizedBox.shrink();
                return _drawerItem(
                    Icons.record_voice_over_outlined, 'Interviewer Dashboard', const Color(0xFF7E57C2), () {
                  Navigator.pop(context);
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => InterviewerDashboardScreen(client: orpc)));
                });
              },
            ),
            FutureBuilder<bool>(
              future: _isAdmissionAdminFuture,
              builder: (context, snapshot) {
                if (snapshot.data != true) return const SizedBox.shrink();
                return _drawerItem(
                    Icons.meeting_room_outlined, 'Students Room Report', const Color(0xFFF5A623), () {
                  Navigator.pop(context);
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => StudentRoomReportScreen(client: orpc)));
                });
              },
            ),
    ];
  }

  /// Drawer for a pure-interviewer account — just the two dashboards and
  /// a profile link, none of the hostel-resident-only items.
  List<Widget> _buildInterviewerOnlyDrawerItems() {
    return [
      _drawerItem(Icons.dashboard_customize_outlined, 'Admission Dashboard', AppColors.navy, () {
        Navigator.pop(context);
        Navigator.push(context,
            MaterialPageRoute(builder: (_) => AdmissionDashboardScreen(client: orpc)));
      }),
      _drawerItem(Icons.record_voice_over_outlined, 'Interviewer Dashboard',
          const Color(0xFF7E57C2), () {
        Navigator.pop(context);
        Navigator.push(context,
            MaterialPageRoute(builder: (_) => InterviewerDashboardScreen(client: orpc)));
      }),
      _drawerItem(Icons.person_outline, 'My Profile', AppColors.primaryDark, () {
        Navigator.pop(context);
        Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileScreen(client: orpc)));
      }),
    ];
  }

  /// Just the two dashboard tiles — the entire home page for a
  /// pure-interviewer account.
  List<Widget> _buildInterviewerOnlyBodyChildren() {
    return [
      _buildHeader(),
      const SizedBox(height: 20),
      _buildSectionHeader(Icons.assignment_ind_outlined, 'Admission', 2),
      const SizedBox(height: 12),
      _responsiveGrid(
        maxTileExtent: 170,
        childAspectRatio: 0.92,
        children: [
          _buildVividTile(
            icon: Icons.dashboard_customize_outlined,
            title: 'Admission Dashboard',
            subtitle: 'Applications, approvals & stats',
            gradientColors: const [Color(0xFF6C3EC9), Color(0xFF34206B)],
            badge: 'ADMIN',
            onTap: () {
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => AdmissionDashboardScreen(client: orpc)));
            },
          ),
          _buildVividTile(
            icon: Icons.record_voice_over_outlined,
            title: 'Interviewer Dashboard',
            subtitle: 'Submitted, pending & checked',
            gradientColors: const [Color(0xFFB39DDB), Color(0xFF7E57C2)],
            badge: 'INTERVIEW',
            onTap: () {
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => InterviewerDashboardScreen(client: orpc)));
            },
          ),
          _buildVividTile(
            icon: Icons.leaderboard_outlined,
            title: 'Interview Summary',
            subtitle: 'Leaderboard & rank-holder analysis',
            gradientColors: const [Color(0xFFF59E0B), Color(0xFFB45309)],
            badge: 'NEW',
            onTap: () {
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => InterviewSummaryScreen(client: orpc)));
            },
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildFullBodyChildren() {
    return [
                _buildHeader(),
                const SizedBox(height: 20),
                FutureBuilder<bool>(
                  future: _isManagementFuture,
                  builder: (context, snapshot) {
                    if (snapshot.data != true) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader(Icons.admin_panel_settings_outlined, 'Management', 1),
                        const SizedBox(height: 12),
                        _buildSpotlightCard(
                          icon: Icons.admin_panel_settings_outlined,
                          title: 'Management',
                          subtitle: 'Profile, reports, dashboards, rooms & emergency contacts',
                          badge: 'ADMIN',
                          color: AppColors.navy,
                          onTap: () {
                            Navigator.push(context,
                                MaterialPageRoute(builder: (_) => ManagementScreen(client: orpc)));
                          },
                        ),
                        const SizedBox(height: 24),
                      ],
                    );
                  },
                ),
                // "Admission" category — Admission Dashboard tile always
                // shown to admin/approver/interviewer group members;
                // Interviewer Dashboard tile further gated to interviewers
                // (and admins) only, so an approver-only user still sees a
                // clean single-tile row rather than a broken one.
                FutureBuilder<bool>(
                  future: _isAdmissionAdminFuture,
                  builder: (context, snapshot) {
                    if (snapshot.data != true) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader(Icons.assignment_ind_outlined, 'Admission', 2),
                        const SizedBox(height: 12),
                        _responsiveGrid(
                          maxTileExtent: 170,
                          childAspectRatio: 0.92,
                          children: [
                            _buildVividTile(
                              icon: Icons.dashboard_customize_outlined,
                              title: 'Admission Dashboard',
                              subtitle: 'Applications, approvals & stats',
                              gradientColors: const [Color(0xFF6C3EC9), Color(0xFF34206B)],
                              badge: 'ADMIN',
                              onTap: () {
                                Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) => AdmissionDashboardScreen(client: orpc)));
                              },
                            ),
                            FutureBuilder<bool>(
                              future: _isInterviewerFuture,
                              builder: (context, interviewerSnapshot) {
                                if (interviewerSnapshot.data != true) {
                                  return const SizedBox.shrink();
                                }
                                return _buildVividTile(
                                  icon: Icons.record_voice_over_outlined,
                                  title: 'Interviewer Dashboard',
                                  subtitle: 'Submitted, pending & checked',
                                  gradientColors: const [Color(0xFFB39DDB), Color(0xFF7E57C2)],
                                  badge: 'INTERVIEW',
                                  onTap: () {
                                    Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                            builder: (_) =>
                                                InterviewerDashboardScreen(client: orpc)));
                                  },
                                );
                              },
                            ),
                            FutureBuilder<bool>(
                              future: _isInterviewerFuture,
                              builder: (context, interviewerSnapshot) {
                                if (interviewerSnapshot.data != true) {
                                  return const SizedBox.shrink();
                                }
                                return _buildVividTile(
                                  icon: Icons.leaderboard_outlined,
                                  title: 'Interview Summary',
                                  subtitle: 'Leaderboard & rank-holder analysis',
                                  gradientColors: const [Color(0xFFF59E0B), Color(0xFFB45309)],
                                  badge: 'NEW',
                                  onTap: () {
                                    Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                            builder: (_) => InterviewSummaryScreen(client: orpc)));
                                  },
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        _buildSectionHeader(Icons.apartment_outlined, 'Hostel Management', 1),
                        const SizedBox(height: 12),
                        _buildSpotlightCard(
                          icon: Icons.meeting_room_outlined,
                          title: 'Room Report',
                          subtitle: 'Room allotment, vacancy stats & seat map',
                          badge: 'ADMIN',
                          color: const Color(0xFFF5A623),
                          onTap: () {
                            Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => StudentRoomReportScreen(client: orpc)));
                          },
                        ),
                        const SizedBox(height: 24),
                      ],
                    );
                  },
                ),
                _buildSectionHeader(Icons.apartment_outlined, 'Hostel Services', 5),
                const SizedBox(height: 12),
                _responsiveGrid(
                  maxTileExtent: 140,
                  childAspectRatio: 0.92,
                  children: [
                    _buildVividTile(
                      icon: Icons.assignment_outlined,
                      title: 'Leave',
                      subtitle: 'Apply & track',
                      gradientColors: const [Color(0xFF35B4EA), Color(0xFF1D7FC4)],
                      onTap: () {
                        Navigator.push(context,
                            MaterialPageRoute(builder: (_) => LeaveScreen(client: orpc)));
                      },
                    ),
                    _buildVividTile(
                      icon: Icons.report_problem_outlined,
                      title: 'Complaints',
                      subtitle: 'Raise & follow up',
                      gradientColors: const [Color(0xFFEF5350), Color(0xFFC62828)],
                      onTap: () {
                        Navigator.push(context,
                            MaterialPageRoute(builder: (_) => ComplaintList(client: orpc)));
                      },
                    ),
                    _buildVividTile(
                      icon: Icons.door_sliding_outlined,
                      title: 'In/Out Hostel',
                      subtitle: 'In/out swipe log',
                      gradientColors: const [Color(0xFF3E5A78), Color(0xFF14304D)],
                      onTap: () {
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => FlapgateSummaryScreen(client: orpc)));
                      },
                    ),
                    _buildVividTile(
                      icon: Icons.emergency_outlined,
                      title: 'Emergency Alert',
                      subtitle: 'Call the warden now',
                      gradientColors: const [Color(0xFFFF7043), Color(0xFFD84315)],
                      onTap: () => callEmergencyNumber(context),
                    ),
                    FutureBuilder<bool>(
                      future: _hasDueInvoicesFuture,
                      builder: (context, snapshot) {
                        final hasDue = snapshot.data == true;
                        return _buildVividTile(
                          icon: Icons.receipt_long_outlined,
                          title: 'Payments',
                          subtitle: hasDue ? 'You have dues' : 'View invoices',
                          gradientColors: const [Color(0xFF7C3AED), Color(0xFF4C1D95)],
                          badge: hasDue ? 'DUE' : null,
                          onTap: () {
                            Navigator.push(context,
                                MaterialPageRoute(builder: (_) => MyTransactionsScreen(client: orpc)));
                          },
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _buildSectionHeader(Icons.celebration_outlined, 'Campus & Events', 2),
                const SizedBox(height: 12),
                _responsiveGrid(
                  maxTileExtent: 140,
                  childAspectRatio: 0.92,
                  children: [
                    _buildVividTile(
                      icon: Icons.event_available_outlined,
                      title: 'Event Registrations',
                      subtitle: 'Your sign-ups',
                      gradientColors: const [Color(0xFF34D399), Color(0xFF059669)],
                      onTap: () {
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => EventRegistrationScreen(client: orpc)));
                      },
                    ),
                    FutureBuilder<String?>(
                      future: _claimStatusFuture,
                      builder: (context, snapshot) {
                        final state = snapshot.data;
                        final label = state == null ? null : kClaimStateLabels[state];
                        return _buildVividTile(
                          icon: Icons.request_quote_outlined,
                          title: 'Claims',
                          subtitle: label == null ? 'Event travel refund' : 'Latest: $label',
                          gradientColors: const [Color(0xFFF59E0B), Color(0xFFB45309)],
                          badge: label?.toUpperCase(),
                          onTap: () async {
                            await Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => ClaimReimbursementScreen(client: orpc)));
                            if (mounted) {
                              setState(() => _claimStatusFuture = _fetchClaimStatus());
                            }
                          },
                        );
                      },
                    ),
                    _buildVividTile(
                      icon: Icons.campaign_outlined,
                      title: 'Notices',
                      subtitle: 'Notice board',
                      gradientColors: const [Color(0xFF22D3EE), Color(0xFF0891B2)],
                      onTap: () {
                        Navigator.push(context,
                            MaterialPageRoute(builder: (_) => NoticeList(client: orpc)));
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _buildSectionHeader(Icons.restaurant_outlined, 'Mess & Dining', 1),
                const SizedBox(height: 12),
                _buildSpotlightCard(
                  icon: Icons.restaurant_menu_outlined,
                  title: 'Mess',
                  subtitle: 'Browse today\'s menu, order meals, and check your wallet',
                  badge: 'NEW',
                  color: AppColors.success,
                  onTap: () {
                    Navigator.push(context,
                        MaterialPageRoute(builder: (_) => MessScreen(client: orpc)));
                  },
                ),
                FutureBuilder<bool>(
                  future: _isMessAdminFuture,
                  builder: (context, messAdminSnapshot) {
                    if (messAdminSnapshot.data != true) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _buildListTile(
                        icon: Icons.admin_panel_settings_outlined,
                        title: 'Mess Admin',
                        subtitle: 'Orders, wallets, menu & reports',
                        color: AppColors.navy,
                        onTap: () {
                          Navigator.push(context,
                              MaterialPageRoute(builder: (_) => MessAdminScreen(client: orpc)));
                        },
                      ),
                    );
                  },
                ),
                const SizedBox(height: 24),
                _buildSectionHeader(Icons.account_circle_outlined, 'My Account', 1),
                const SizedBox(height: 12),
                _buildListTile(
                  icon: Icons.person_outline,
                  title: 'My Profile',
                  subtitle: 'Your admission application details',
                  color: AppColors.primaryDark,
                  onTap: () {
                    Navigator.push(context,
                        MaterialPageRoute(builder: (_) => ProfileScreen(client: orpc)));
                  },
                ),
    ];
  }

  /// A grid whose column count adapts to the available width instead of
  /// a fixed count — tiles keep a roughly consistent, comfortable size
  /// on any screen (phone, tablet, desktop) rather than a hard-coded
  /// 2-column layout that leaves a wide window mostly empty or crams a
  /// narrow one.
  Widget _responsiveGrid({
    required List<Widget> children,
    double maxTileExtent = 170,
    double childAspectRatio = 1.0,
  }) {
    return GridView.extent(
      maxCrossAxisExtent: maxTileExtent,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: childAspectRatio,
      children: children,
    );
  }

  /// A compact, icon-first colour tile — a centered icon badge with the
  /// title/subtitle underneath, like an app launcher icon, rather than a
  /// larger illustrated card. Deliberately has no background artwork
  /// (the previous large faded corner icon + blob), which was both the
  /// main source of visual clutter between tiles and of the heavier
  /// shadow that made the gaps in the grid look dark.
  Widget _buildVividTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Color> gradientColors,
    String? badge,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradientColors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: gradientColors.first.withOpacity(0.20),
              blurRadius: 6,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Stack(
          children: [
            if (badge != null)
              Positioned(
                top: -2,
                right: -2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      color: gradientColors.last,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.24),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 22, color: Colors.white),
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.32),
            blurRadius: 22,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            // Soft diagonal shine — reads as a brighter, more polished
            // surface than a flat gradient fill.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    stops: const [0.0, 0.4, 1.0],
                    colors: [
                      Colors.white.withOpacity(0.14),
                      Colors.white.withOpacity(0.0),
                      Colors.white.withOpacity(0.0),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: -30,
              top: -30,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.08),
                ),
              ),
            ),
            Positioned(
              right: 30,
              bottom: -40,
              child: Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.06),
                ),
              ),
            ),
            FutureBuilder<Map<String, dynamic>?>(
              future: _userDetailsFuture,
              builder: (context, snapshot) {
                final name = snapshot.data?['name'] as String?;
                final initial = (name != null && name.trim().isNotEmpty)
                    ? name.trim()[0].toUpperCase()
                    : 'S';
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withOpacity(0.6), width: 2),
                      ),
                      child: CircleAvatar(
                        radius: 28,
                        backgroundColor: Colors.white,
                        child: Text(
                          initial,
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: 22,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _greeting(),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            (name != null && name.isNotEmpty) ? name : 'Welcome',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.16),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.school_outlined, size: 13, color: Colors.white),
                                SizedBox(width: 5),
                                Text(
                                  'RVG Educational Foundation',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FutureBuilder<bool>(
                            future: _isAdmissionAdminFuture,
                            builder: (context, adminSnapshot) {
                              if (adminSnapshot.data != true) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: AppColors.accentGold,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.shield_outlined, size: 13, color: AppColors.navy),
                                      SizedBox(width: 5),
                                      Text(
                                        'Admin Access',
                                        style: TextStyle(
                                          color: AppColors.navy,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(IconData icon, String title, int count) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [AppColors.primary, AppColors.primaryDark],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 14, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
            letterSpacing: 0.1,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            height: 1,
            color: AppColors.divider,
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '$count',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: AppColors.primaryDark,
            ),
          ),
        ),
      ],
    );
  }

  Widget _drawerItem(IconData icon, String title, Color color, VoidCallback onTap) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(title,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
      onTap: onTap,
    );
  }

  /// A wide, highlighted feature card — used for a feature that deserves
  /// more visual weight than the standard grid tile or list row (e.g. a
  /// newly-added, multi-part feature), with an optional small badge like
  /// "NEW".
  Widget _buildSpotlightCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    String? badge,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            colors: [color, color.withOpacity(0.78)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.28),
              blurRadius: 14,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.18),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 28, color: Colors.white),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: color,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios, color: Colors.white, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildListTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return AppCard(
      margin: EdgeInsets.zero,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [color, color.withOpacity(0.7)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 22, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
        ],
      ),
    );
  }
}
