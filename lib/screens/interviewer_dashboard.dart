import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/admission_dashboard.dart';
import 'package:untitled/screens/interviewer_application_list.dart';
import 'package:untitled/screens/profile.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/services/notice_notification_service.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Interviewer Dashboard — mirrors the Odoo `is.dashboard` "Interviewer
/// Dashboard" view: three stat tiles (Total Submitted, Pending By
/// Interviewer, Checked By Interviewer), a Male/Female-by-seat-type
/// breakdown chart, plus hostel-wise, rank-wise and state-wise applicant
/// analytics. Tapping a tile opens the matching filtered list, and each
/// row in that list opens straight into the Interview Sheet.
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

class _GenderBreakdown {
  final String category;
  final int female;
  final int male;

  const _GenderBreakdown({required this.category, required this.female, required this.male});
}

class _CategoryCount {
  final String label;
  final int count;

  const _CategoryCount(this.label, this.count);
}

class _AnalyticsData {
  final List<_CategoryCount> hostelCounts;
  final List<_CategoryCount> rankCounts;
  final List<_CategoryCount> stateCounts;

  const _AnalyticsData({
    required this.hostelCounts,
    required this.rankCounts,
    required this.stateCounts,
  });
}

class _InterviewerDashboardScreenState extends State<InterviewerDashboardScreen> {
  static const List<dynamic> _baseFilter = [
    ['application_type', '=', 'New'],
    ['current_term', '=', 41],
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
    ['current_term', '=', 41],
  ];

  static const List<dynamic> _checkedDomain = [
    ['state', '=', 'Approved By Interviewer'],
    ..._baseFilter,
  ];

  // Fixed vivid palette cycled across chart categories (hostels, ranks,
  // states) whose count/order isn't known ahead of time.
  static const List<Color> _palette = [
    Color(0xFF3B82F6),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFF8B5CF6),
    Color(0xFF06B6D4),
    Color(0xFFEC4899),
    Color(0xFF64748B),
  ];

  Color _paletteColor(int i) => _palette[i % _palette.length];

  // Reference "student portal dashboard" colour scheme for the wide/
  // Windows layout: vivid violet sidebar + welcome banner, soft lavender
  // page background, white stat/chart cards.
  static const Color _brandPurple = Color(0xFF8B5CF6);
  static const Color _brandPurpleDark = Color(0xFF6D3FC4);
  static const Color _softBg = Color(0xFFF5F1FE);

  late Future<List<int>> _counts;
  late Future<List<_GenderBreakdown>> _breakdown;
  late Future<_AnalyticsData> _analytics;
  late Future<Map<String, dynamic>?> _userDetailsFuture;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _counts = _fetchCounts();
    _breakdown = _fetchGenderBreakdown();
    _analytics = _fetchAnalytics();
    _userDetailsFuture = _fetchUserDetails();
  }

  /// Re-runs every dashboard query (tiles, gender chart, hostel/rank/state
  /// analytics) — used by the refresh button in the top bar / app bar.
  Future<void> _refreshAll() async {
    setState(() {
      _refreshing = true;
      _counts = _fetchCounts();
      _breakdown = _fetchGenderBreakdown();
      _analytics = _fetchAnalytics();
    });
    try {
      await Future.wait([_counts, _breakdown, _analytics]);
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

  /// Odoo many2one/selection values come back as `[id, name]`; empty
  /// groups come back as `false`.
  String _groupLabel(dynamic v) {
    if (v == null || v == false) return 'Unspecified';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  Future<List<_GenderBreakdown>> _fetchGenderBreakdown() async {
    try {
      final result = await widget.client.callKw({
        'model': 'student.application',
        'method': 'read_group',
        'args': [
          _totalSubmittedDomain,
          ['hostel_seat_type', 'gender'],
          ['hostel_seat_type', 'gender'],
        ],
        'kwargs': {'lazy': false},
      });

      final pivot = <String, Map<String, int>>{};
      for (final g in (result as List)) {
        final seat = _groupLabel(g['hostel_seat_type']);
        final gender = _groupLabel(g['gender']).toLowerCase();
        final count = ((g['__count'] ?? 0) as num).toInt();
        final bucket = pivot.putIfAbsent(seat, () => {'female': 0, 'male': 0});
        if (gender.contains('female')) {
          bucket['female'] = (bucket['female'] ?? 0) + count;
        } else if (gender.contains('male')) {
          bucket['male'] = (bucket['male'] ?? 0) + count;
        }
      }

      final list = pivot.entries
          .map((e) =>
              _GenderBreakdown(category: e.key, female: e.value['female'] ?? 0, male: e.value['male'] ?? 0))
          .where((b) => b.female + b.male > 0)
          .toList();
      list.sort((a, b) => (b.female + b.male).compareTo(a.female + a.male));
      return list;
    } catch (e) {
      print('Error fetching interviewer gender breakdown: $e');
      rethrow;
    }
  }

  /// Server-side aggregation via `read_group` — counts applications in
  /// the interviewer's working population by [field], sorted
  /// highest-first. When [excludeUnspecified] is true, records with no
  /// value on [field] are dropped entirely rather than shown as
  /// "Unspecified".
  Future<List<_CategoryCount>> _fetchGroupCounts(
    String field, {
    bool excludeUnspecified = false,
  }) async {
    final result = await widget.client.callKw({
      'model': 'student.application',
      'method': 'read_group',
      'args': [
        _totalSubmittedDomain,
        [field],
        [field],
      ],
      'kwargs': {},
    });

    final list = (result as List)
        .where((g) => !excludeUnspecified || (g[field] != null && g[field] != false))
        .map((g) => _CategoryCount(
              _groupLabel(g[field]),
              ((g['__count'] ?? g['${field}_count'] ?? 0) as num).toInt(),
            ))
        .where((c) => c.count > 0)
        .toList();
    list.sort((a, b) => b.count.compareTo(a.count));
    return list;
  }

  Future<_AnalyticsData> _fetchAnalytics() async {
    try {
      final hostelFuture = _fetchGroupCounts('hostel_name');
      final rankFuture = _fetchGroupCounts('ipc_inter_rank', excludeUnspecified: true);
      final stateFuture = _fetchGroupCounts('personal_state_name', excludeUnspecified: true);

      final hostelCounts = await hostelFuture;
      final rankCounts = await rankFuture;
      final stateCounts = await stateFuture;

      return _AnalyticsData(
        hostelCounts: hostelCounts,
        rankCounts: rankCounts,
        stateCounts: stateCounts,
      );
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

  Widget _analyticsCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.10),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 22, color: AppColors.primaryDark),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _legendRow(Color color, String label, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          ),
          Text('$count',
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
        ],
      ),
    );
  }

  Widget _buildChartCard(List<_GenderBreakdown> data) {
    if (data.isEmpty) {
      return _analyticsCard(
        title: 'Applications by Gender & Seat Type',
        icon: Icons.people_outline,
        child: const EmptyState(message: 'No data yet', icon: Icons.bar_chart_outlined),
      );
    }

    const female = Color(0xFFAED8EA);
    const male = Color(0xFF1D7FC4);
    final maxCount = data
        .map((e) => e.female > e.male ? e.female : e.male)
        .reduce((a, b) => a > b ? a : b)
        .toDouble();

    return _analyticsCard(
      title: 'Applications by Gender & Seat Type',
      icon: Icons.people_outline,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 10, height: 10, decoration: const BoxDecoration(color: female, shape: BoxShape.circle)),
              const SizedBox(width: 5),
              const Text('Female', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
              const SizedBox(width: 14),
              Container(width: 10, height: 10, decoration: const BoxDecoration(color: male, shape: BoxShape.circle)),
              const SizedBox(width: 5),
              const Text('Male', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                maxY: maxCount * 1.25,
                barTouchData: BarTouchData(enabled: false),
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (value, meta) {
                        final i = value.toInt();
                        if (i < 0 || i >= data.length) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            data[i].category,
                            style: const TextStyle(
                                fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < data.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 6,
                      barRods: [
                        BarChartRodData(
                            toY: data[i].female.toDouble(),
                            color: female,
                            width: 16,
                            borderRadius: BorderRadius.circular(4)),
                        BarChartRodData(
                            toY: data[i].male.toDouble(),
                            color: male,
                            width: 16,
                            borderRadius: BorderRadius.circular(4)),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Vertical bar chart + legend — used for hostel-wise and state-wise
  /// counts, where category order isn't inherently meaningful.
  Widget _buildBarLegendCard({
    required String title,
    required IconData icon,
    required List<_CategoryCount> data,
  }) {
    if (data.isEmpty) {
      return _analyticsCard(
        title: title,
        icon: icon,
        child: const EmptyState(message: 'No data yet', icon: Icons.bar_chart_outlined),
      );
    }

    final top = data.take(8).toList();
    final maxCount = top.map((e) => e.count).reduce((a, b) => a > b ? a : b).toDouble();

    return _analyticsCard(
      title: title,
      icon: icon,
      child: Column(
        children: [
          SizedBox(
            height: 170,
            child: BarChart(
              BarChartData(
                maxY: maxCount * 1.25,
                barTouchData: BarTouchData(enabled: false),
                titlesData: const FlTitlesData(show: false),
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                barGroups: [
                  for (var i = 0; i < top.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: top[i].count.toDouble(),
                          color: _paletteColor(i),
                          width: 20,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < top.length; i++) _legendRow(_paletteColor(i), top[i].label, top[i].count),
          if (data.length > top.length)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '+${data.length - top.length} more',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Ranked horizontal-bar list — a more natural fit for an inherently
  /// ordered category like rank than a plain vertical [BarChart].
  Widget _buildRankedBarCard({
    required String title,
    required IconData icon,
    required List<_CategoryCount> data,
  }) {
    if (data.isEmpty) {
      return _analyticsCard(
        title: title,
        icon: icon,
        child: const EmptyState(message: 'No data yet', icon: Icons.leaderboard_outlined),
      );
    }

    final maxCount = data.map((e) => e.count).reduce((a, b) => a > b ? a : b);

    return _analyticsCard(
      title: title,
      icon: icon,
      child: Column(
        children: [
          for (var i = 0; i < data.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == data.length - 1 ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          data[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${data[i].count}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: _paletteColor(i),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      value: maxCount == 0 ? 0 : data[i].count / maxCount,
                      minHeight: 10,
                      backgroundColor: _paletteColor(i).withOpacity(0.14),
                      valueColor: AlwaysStoppedAnimation<Color>(_paletteColor(i)),
                    ),
                  ),
                ],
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
            ? [BoxShadow(color: _brandPurple.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 4))]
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
                  child: CircularProgressIndicator(strokeWidth: 2, color: iconColor ?? _brandPurpleDark),
                )
              : Icon(Icons.refresh, size: 18, color: iconColor ?? _brandPurpleDark),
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
                BoxShadow(color: _brandPurple.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 4)),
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
                  backgroundColor: _brandPurple.withOpacity(0.15),
                  child: Text(initial,
                      style: const TextStyle(
                          color: _brandPurpleDark, fontWeight: FontWeight.w800, fontSize: 18)),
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
                    BoxShadow(color: _brandPurple.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 4)),
                  ]),
                  child: const Icon(Icons.notifications_outlined, size: 18, color: _brandPurpleDark),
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
              colors: [_brandPurple, _brandPurpleDark],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(color: _brandPurple.withOpacity(0.35), blurRadius: 20, offset: const Offset(0, 12)),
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
                        gradient: LinearGradient(colors: [_brandPurple, _brandPurpleDark]),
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
                        gradientColors: const [Color(0xFF8B5CF6), Color(0xFF6D3FC4)],
                        onTap: () => _openList('Total Submitted Forms', _totalSubmittedDomain),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _buildTile(
                        title: 'Pending By Interviewer',
                        count: counts[1],
                        icon: Icons.hourglass_empty_outlined,
                        gradientColors: const [Color(0xFF6366F1), Color(0xFF4338CA)],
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
                        gradientColors: const [Color(0xFFD946EF), Color(0xFFA21CAF)],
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
                        gradientColors: const [Color(0xFF8B5CF6), Color(0xFF6D3FC4)],
                        onTap: () => _openList('Total Submitted Forms', _totalSubmittedDomain),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildTile(
                        title: 'Pending By Interviewer',
                        count: counts[1],
                        icon: Icons.hourglass_empty_outlined,
                        gradientColors: const [Color(0xFF6366F1), Color(0xFF4338CA)],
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
                  gradientColors: const [Color(0xFFD946EF), Color(0xFFA21CAF)],
                  onTap: () => _openList('Checked By Interviewer', _checkedDomain),
                ),
              ],
              const SizedBox(height: 24),
              if (isWide) ...[
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: FutureBuilder<List<_GenderBreakdown>>(
                          future: _breakdown,
                          builder: (context, s) => _wrapAsyncChart(s, () => _buildChartCard(s.data!)),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: FutureBuilder<_AnalyticsData>(
                          future: _analytics,
                          builder: (context, s) => _wrapAsyncChart(
                            s,
                            () => _buildBarLegendCard(
                              title: 'Applicants by Hostel',
                              icon: Icons.apartment_outlined,
                              data: s.data!.hostelCounts,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: FutureBuilder<_AnalyticsData>(
                          future: _analytics,
                          builder: (context, s) => _wrapAsyncChart(
                            s,
                            () => _buildRankedBarCard(
                              title: 'Applicants by IPC/Inter Rank',
                              icon: Icons.leaderboard_outlined,
                              data: s.data!.rankCounts,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: FutureBuilder<_AnalyticsData>(
                          future: _analytics,
                          builder: (context, s) => _wrapAsyncChart(
                            s,
                            () => _buildBarLegendCard(
                              title: 'Applicants by Home State',
                              icon: Icons.map_outlined,
                              data: s.data!.stateCounts,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                FutureBuilder<List<_GenderBreakdown>>(
                  future: _breakdown,
                  builder: (context, s) => _wrapAsyncChart(s, () => _buildChartCard(s.data!)),
                ),
                const SizedBox(height: 16),
                FutureBuilder<_AnalyticsData>(
                  future: _analytics,
                  builder: (context, s) => _wrapAsyncChart(
                    s,
                    () => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildBarLegendCard(
                          title: 'Applicants by Hostel',
                          icon: Icons.apartment_outlined,
                          data: s.data!.hostelCounts,
                        ),
                        const SizedBox(height: 16),
                        _buildRankedBarCard(
                          title: 'Applicants by IPC/Inter Rank',
                          icon: Icons.leaderboard_outlined,
                          data: s.data!.rankCounts,
                        ),
                        const SizedBox(height: 16),
                        _buildBarLegendCard(
                          title: 'Applicants by Home State',
                          icon: Icons.map_outlined,
                          data: s.data!.stateCounts,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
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
            Icon(icon, size: 22, color: active ? _brandPurpleDark : Colors.white70),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                color: active ? _brandPurpleDark : Colors.white70,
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
          colors: [_brandPurple, _brandPurpleDark],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(color: _brandPurple.withOpacity(0.35), blurRadius: 24, offset: const Offset(0, 12)),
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
                  errorBuilder: (_, __, ___) => const Icon(Icons.school, color: _brandPurple, size: 90),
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
                const InotroBrandFooter(dense: true, accentColor: _brandPurple),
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
