import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/admission_dashboard.dart';
import 'package:untitled/screens/interviewer_analytics.dart';
import 'package:untitled/screens/interviewer_application_list.dart';
import 'package:untitled/screens/profile.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/services/notice_notification_service.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Interviewer Dashboard — mirrors the Odoo `is.dashboard` "Interviewer
/// Dashboard" view: three stat tiles (Total Submitted, Pending By
/// Interviewer, Checked By Interviewer) and the column-chart reports in
/// `interviewer_analytics.dart`. Tapping a tile or a column opens the
/// matching filtered list, and each row in that list opens straight into the Interview Sheet.
///
/// A pure-interviewer account lands here directly after login (see
/// `main.dart`), so this screen also carries its own navigation: a
/// persistent sidebar on wide/desktop screens, a drawer on narrow ones.
class InterviewerDashboardScreen extends StatefulWidget {
  final OdooClient client;

  const InterviewerDashboardScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<InterviewerDashboardScreen> createState() => _InterviewerDashboardScreenState();
}

class _InterviewerDashboardScreenState extends State<InterviewerDashboardScreen> {
  static const List<dynamic> _baseFilter = [
    ['application_type', '=', 'New'],
    ['current_term', '=', 44],
  ];

  // States reached once an application is at or past admin validation —
  // this is the interviewer's overall working population.
  static const List<dynamic> _totalSubmittedDomain = [
    ..._baseFilter,
    '|',
    '|',
    '|',
    '|',
    ['state', '=', 'Validated By Admin'],
    ['state', '=', 'Approved By Interviewer'],
    ['state', '=', 'Approved By Admission committee'],
    ['state', '=', 'Provisional Admission'],
    ['state', '=', 'Student'],
  ];

  static const List<dynamic> _pendingDomain = [
    ['state', '=', 'Validated By Admin'],
    ['current_term', '=', 44],
  ];

  static const List<dynamic> _checkedDomain = [
    ['state', '=', 'Approved By Interviewer'],
    ..._baseFilter,
  ];

  // Reference "student portal dashboard" colour scheme for the wide/
  // Windows layout: vivid violet sidebar + welcome banner, soft lavender
  // page background, white stat/chart cards.
  static const Color _brandTeal = Color(0xFF0A7C82);
  static const Color _brandNavy = Color(0xFF1F3A5F);
  static const Color _softBg = Color(0xFFF7F3EC);

  late Future<List<int>> _counts;
  late Future<List<Applicant>> _analytics;
  bool _byGender = false;
  late Future<Map<String, dynamic>?> _userDetailsFuture;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _counts = _fetchCounts();
    _analytics = _fetchAnalytics();
    _userDetailsFuture = _fetchUserDetails();
  }

  /// Re-runs every dashboard query (tiles and analysis reports) — used by the refresh button in the top bar / app bar.
  Future<void> _refreshAll() async {
    setState(() {
      _refreshing = true;
      _counts = _fetchCounts();
      _analytics = _fetchAnalytics();
    });
    try {
      await Future.wait([_counts, _analytics]);
    } catch (_) {
      // Errors already surface via each FutureBuilder's own ErrorView.
    }
    if (mounted) setState(() => _refreshing = false);
  }

  Future<Map<String, dynamic>?> _fetchUserDetails() async {
    try {
      final userId = await SessionHelper.getUserId();
      if (userId == null) return null;
      final response = await widget.client.callKw({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [userId]
        ],
        'kwargs': {
          'fields': ['name', 'email']
        },
      });
      return response.isNotEmpty ? response[0] : null;
    } catch (e) {
      print('Error fetching user details: $e');
      return null;
    }
  }

  Future<int> _fetchCount(List<dynamic> domain) async {
    final result = await widget.client.callKw({
      'model': 'student.application',
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });
    return result as int;
  }

  Future<List<int>> _fetchCounts() async {
    try {
      return await Future.wait([
        _fetchCount(_totalSubmittedDomain),
        _fetchCount(_pendingDomain),
        _fetchCount(_checkedDomain),
      ]);
    } catch (e) {
      print('Error fetching interviewer dashboard counts: $e');
      rethrow;
    }
  }

  /// One fetch of the interviewer's working population; the analysis
  /// reports are all calculated from it.
  Future<List<Applicant>> _fetchAnalytics() async {
    try {
      final rows = await widget.client.callKw({
        'model': 'student.application',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': _totalSubmittedDomain,
          'fields': Applicant.fields,
          'limit': 5000,
        },
      });
      return [for (final r in (rows as List)) Applicant.fromOdoo(r as Map)];
    } catch (e) {
      print('Error fetching interviewer analytics: $e');
      rethrow;
    }
  }

  void _openList(String title, List<dynamic> domain) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            InterviewerApplicationList(client: widget.client, title: title, domain: domain),
      ),
    );
  }

  Widget _reports({required bool isWide}) {
    return FutureBuilder<List<Applicant>>(
      future: _analytics,
      builder: (context, s) => _wrapAsyncChart(
        s,
        () => InterviewerAnalytics(
          applicants: s.data!,
          isWide: isWide,
          byGender: _byGender,
          onByGenderChanged: (v) => setState(() => _byGender = v),
          onOpenGroup: (title, ids) => _openList(title, [
            ['id', 'in', ids]
          ]),
        ),
      ),
    );
  }

  Future<void> _logout() async {
    await SessionHelper.clearSession();
    await NoticeNotificationService.clearSession();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
  }

  /// Fully colour-filled gradient stat card — each tile gets its own
  /// hue from the same violet/indigo/magenta family as the sidebar and
  /// welcome banner, so the row reads as vivid and varied while still
  /// belonging to this dashboard's theme (rather than a plain white
  /// card with just a small coloured icon, which barely reads as
  /// "colourful" at a glance).
  Widget _buildTile({
    required String title,
    required int count,
    required IconData icon,
    required VoidCallback onTap,
    required List<Color> gradientColors,
    bool showPendingBadge = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: gradientColors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: gradientColors.first.withOpacity(0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.22),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: Colors.white, size: 20),
                ),
                const SizedBox(height: 14),
                Text('$count',
                    style: const TextStyle(
                        fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 4),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white70,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
          if (showPendingBadge && count > 0)
            Positioned(
              top: -8,
              right: -6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.danger,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white, width: 1.5),
                  boxShadow: [
                    BoxShadow(
                        color: AppColors.danger.withOpacity(0.4),
                        blurRadius: 6,
                        offset: const Offset(0, 2)),
                  ],
                ),
                child: const Text('Pending',
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }

  /// Shared loading/error handling for a chart's own `FutureBuilder`, so
  /// each chart cell in the wide-layout grid can resolve independently.
  Widget _wrapAsyncChart<T>(AsyncSnapshot<T> snapshot, Widget Function() builder) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: LoadingView(),
      );
    } else if (snapshot.hasError) {
      return ErrorView(message: 'Error loading chart: ${snapshot.error}');
    }
    return builder();
  }

  /// Small round icon button matching the top bar / app bar's white
  /// pill style, swapping to a spinner while a refresh is in flight.
  Widget _refreshButton({Color? iconColor, Color? background}) {
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: background ?? Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: background == null
            ? [BoxShadow(color: _brandTeal.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 4))]
            : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _refreshing ? null : _refreshAll,
        child: SizedBox(
          width: 18,
          height: 18,
          child: _refreshing
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: iconColor ?? _brandNavy),
                )
              : Icon(Icons.refresh, size: 18, color: iconColor ?? _brandNavy),
        ),
      ),
    );
  }

  /// Search field + user avatar/role + notification bell — decorative
  /// top bar matching the reference dashboard, shown above the welcome
  /// banner on wide/desktop layouts only.
  Widget _buildTopBar() {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(color: _brandTeal.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 4)),
              ],
            ),
            child: const Row(
              children: [
                Icon(Icons.search, size: 20, color: AppColors.textSecondary),
                SizedBox(width: 12),
                Text('Search', style: TextStyle(color: AppColors.textSecondary, fontSize: 15)),
              ],
            ),
          ),
        ),
        const SizedBox(width: 18),
        FutureBuilder<Map<String, dynamic>?>(
          future: _userDetailsFuture,
          builder: (context, snapshot) {
            final name = (snapshot.data?['name'] as String?) ?? 'Interviewer';
            final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'I';
            return Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: _brandTeal.withOpacity(0.15),
                  child: Text(initial,
                      style: const TextStyle(
                          color: _brandNavy, fontWeight: FontWeight.w800, fontSize: 18)),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: const TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                    const Text('Interviewer',
                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  ],
                ),
                const SizedBox(width: 12),
                _refreshButton(),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [
                    BoxShadow(color: _brandTeal.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 4)),
                  ]),
                  child: const Icon(Icons.notifications_outlined, size: 18, color: _brandNavy),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  /// Purple gradient hero greeting, matching the reference's "Welcome
  /// back, John!" banner.
  Widget _buildWelcomeBanner() {
    final now = DateTime.now();
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    final dateLabel = '${months[now.month - 1]} ${now.day}, ${now.year}';

    return FutureBuilder<Map<String, dynamic>?>(
      future: _userDetailsFuture,
      builder: (context, snapshot) {
        final name = (snapshot.data?['name'] as String?) ?? 'there';
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(26),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [_brandTeal, _brandNavy],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(color: _brandTeal.withOpacity(0.35), blurRadius: 20, offset: const Offset(0, 12)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              children: [
                Positioned(
                  right: -30,
                  top: -30,
                  child: Container(
                    width: 130,
                    height: 130,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.10)),
                  ),
                ),
                Positioned(
                  right: 30,
                  bottom: -50,
                  child: Icon(Icons.record_voice_over_outlined, size: 110, color: Colors.white.withOpacity(0.14)),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dateLabel,
                        style: const TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 12),
                    Text('Welcome back, $name!',
                        style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    const Text('Here is what needs your attention today',
                        style: TextStyle(color: Colors.white70, fontSize: 16, fontWeight: FontWeight.w500)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _dashboardContent({required bool isWide}) {
    return FutureBuilder<List<int>>(
      future: _counts,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView();
        } else if (snapshot.hasError) {
          return ErrorView(message: 'Error: ${snapshot.error}');
        }

        final counts = snapshot.data!;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isWide) ...[
                _buildTopBar(),
                const SizedBox(height: 20),
                _buildWelcomeBanner(),
                const SizedBox(height: 24),
              ] else ...[
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [_brandTeal, _brandNavy]),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.record_voice_over_outlined, size: 14, color: Colors.white),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Interviewer Dashboard',
                        style: TextStyle(
                            fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildTile(
                        title: 'Total Submitted Forms',
                        count: counts[0],
                        icon: Icons.send_outlined,
                        gradientColors: const [Color(0xFF0A7C82), Color(0xFF1F3A5F)],
                        onTap: () => _openList('Total Submitted Forms', _totalSubmittedDomain),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _buildTile(
                        title: 'Pending By Interviewer',
                        count: counts[1],
                        icon: Icons.hourglass_empty_outlined,
                        gradientColors: const [Color(0xFF2B5278), Color(0xFF152238)],
                        showPendingBadge: true,
                        onTap: () => _openList('Pending By Interviewer', _pendingDomain),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _buildTile(
                        title: 'Checked By Interviewer',
                        count: counts[2],
                        icon: Icons.fact_check_outlined,
                        gradientColors: const [Color(0xFFC99454), Color(0xFF8E5C32)],
                        onTap: () => _openList('Checked By Interviewer', _checkedDomain),
                      ),
                    ),
                  ],
                )
              else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildTile(
                        title: 'Total Submitted Forms',
                        count: counts[0],
                        icon: Icons.send_outlined,
                        gradientColors: const [Color(0xFF0A7C82), Color(0xFF1F3A5F)],
                        onTap: () => _openList('Total Submitted Forms', _totalSubmittedDomain),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildTile(
                        title: 'Pending By Interviewer',
                        count: counts[1],
                        icon: Icons.hourglass_empty_outlined,
                        gradientColors: const [Color(0xFF2B5278), Color(0xFF152238)],
                        showPendingBadge: true,
                        onTap: () => _openList('Pending By Interviewer', _pendingDomain),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildTile(
                  title: 'Checked By Interviewer',
                  count: counts[2],
                  icon: Icons.fact_check_outlined,
                  gradientColors: const [Color(0xFFC99454), Color(0xFF8E5C32)],
                  onTap: () => _openList('Checked By Interviewer', _checkedDomain),
                ),
              ],
              const SizedBox(height: 24),
              _reports(isWide: isWide),
            ],
          ),
        );
      },
    );
  }

  /// Nav row matching the reference sidebar: the active item is a solid
  /// white pill with violet icon/text; inactive items sit directly on
  /// the violet background in white/white70.
  Widget _sidebarNavItem({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          boxShadow: active
              ? [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 12, offset: const Offset(0, 6))]
              : null,
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: active ? _brandNavy : Colors.white70),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                color: active ? _brandNavy : Colors.white70,
                fontSize: 15.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sidebar() {
    return Container(
      width: 240,
      margin: const EdgeInsets.fromLTRB(16, 16, 0, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_brandTeal, _brandNavy],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(color: _brandTeal.withOpacity(0.35), blurRadius: 24, offset: const Offset(0, 12)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Center(
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 16, offset: const Offset(0, 6))],
                ),
                child: Image.asset(
                  'assets/rvg_hexagon_logo.png',
                  height: 90,
                  errorBuilder: (_, __, ___) => const Icon(Icons.school, color: _brandTeal, size: 90),
                ),
              ),
            ),
            const SizedBox(height: 24),
            _sidebarNavItem(
              icon: Icons.dashboard_outlined,
              label: 'Dashboard',
              active: true,
              onTap: () {},
            ),
            _sidebarNavItem(
              icon: Icons.dashboard_customize_outlined,
              label: 'Admission Dashboard',
              active: false,
              onTap: () {
                Navigator.push(context,
                    MaterialPageRoute(builder: (_) => AdmissionDashboardScreen(client: widget.client)));
              },
            ),
            _sidebarNavItem(
              icon: Icons.person_outline,
              label: 'My Profile',
              active: false,
              onTap: () {
                Navigator.push(
                    context, MaterialPageRoute(builder: (_) => ProfileScreen(client: widget.client)));
              },
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _sidebarNavItem(
                icon: Icons.logout,
                label: 'Logout',
                active: false,
                onTap: _logout,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 900;
        if (isWide) {
          return Scaffold(
            backgroundColor: _softBg,
            body: Column(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sidebar(),
                      Expanded(
                        child: _dashboardContent(isWide: true),
                      ),
                    ],
                  ),
                ),
                const InotroBrandFooter(dense: true, accentColor: _brandTeal),
              ],
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('Interviewer Dashboard'),
            actions: [
              _refreshing
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      ),
                    )
                  : IconButton(
                      tooltip: 'Refresh',
                      icon: const Icon(Icons.refresh),
                      onPressed: _refreshAll,
                    ),
              IconButton(
                tooltip: 'Admission Dashboard',
                icon: const Icon(Icons.dashboard_customize_outlined),
                onPressed: () {
                  Navigator.push(context,
                      MaterialPageRoute(builder: (_) => AdmissionDashboardScreen(client: widget.client)));
                },
              ),
              IconButton(
                tooltip: 'My Profile',
                icon: const Icon(Icons.person_outline),
                onPressed: () {
                  Navigator.push(
                      context, MaterialPageRoute(builder: (_) => ProfileScreen(client: widget.client)));
                },
              ),
              IconButton(
                tooltip: 'Logout',
                icon: const Icon(Icons.logout),
                onPressed: _logout,
              ),
            ],
          ),
          body: AppScreenBackground(child: _dashboardContent(isWide: false)),
        );
      },
    );
  }
}
