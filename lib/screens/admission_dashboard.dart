import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/admission_application_list.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Admin "Level 1" admission dashboard — mirrors the Odoo `is.dashboard`
/// tile layout for `student.application` (New Admission October-2026):
/// one wide "Total Application Registered" tile, then a grid of
/// state-filtered counts. Tapping a tile opens the matching filtered list
/// via [AdmissionApplicationList].
///
/// Every tile's domain is scoped to `application_type = 'New'` and
/// `current_term = 41` (the October 2026 cycle), read directly off the
/// Odoo dashboard tile configs — this is hardcoded to that specific term
/// for now, same as the Odoo side.
class AdmissionDashboardScreen extends StatefulWidget {
  final OdooClient client;

  const AdmissionDashboardScreen({Key? key, required this.client}) : super(key: key);

  @override
  _AdmissionDashboardScreenState createState() => _AdmissionDashboardScreenState();
}

class _Tile {
  final String title;
  final List<dynamic> domain;
  final IconData icon;
  final Color color;

  const _Tile({
    required this.title,
    required this.domain,
    required this.icon,
    required this.color,
  });
}

class _CategoryCount {
  final String label;
  final int count;

  const _CategoryCount(this.label, this.count);
}

class _AnalyticsData {
  final List<_CategoryCount> hostelCounts;
  final List<_CategoryCount> rankCounts;
  final List<int> ipccBuckets;
  final double ipccAverage;

  const _AnalyticsData({
    required this.hostelCounts,
    required this.rankCounts,
    required this.ipccBuckets,
    required this.ipccAverage,
  });
}

class _AdmissionDashboardScreenState extends State<AdmissionDashboardScreen> {
  static const List<dynamic> _baseFilter = [
    ['application_type', '=', 'New'],
    ['current_term', '=', 41],
  ];

  static final List<_Tile> _secondaryTiles = [
    _Tile(
      title: 'Total Forms in Draft',
      domain: [..._baseFilter, ['state', '=', 'Draft']],
      icon: Icons.edit_note_outlined,
      color: const Color(0xFF64748B),
    ),
    _Tile(
      title: 'Total Submitted Forms',
      domain: [..._baseFilter, ['state', '=', 'Submitted']],
      icon: Icons.send_outlined,
      color: const Color(0xFF3B82F6),
    ),
    _Tile(
      title: 'Pending Forms By Admin',
      domain: [..._baseFilter, ['state', '=', 'Submitted']],
      icon: Icons.hourglass_empty_outlined,
      color: const Color(0xFFF59E0B),
    ),
    _Tile(
      title: 'Sent For Correction',
      domain: [..._baseFilter, ['state', '=', 'Sent Back For Correction']],
      icon: Icons.undo_outlined,
      color: const Color(0xFFEF4444),
    ),
    _Tile(
      title: 'Validated By Admin',
      domain: [..._baseFilter, ['state', '=', 'Validated By Admin']],
      icon: Icons.verified_outlined,
      color: const Color(0xFF10B981),
    ),
    _Tile(
      title: 'Hold',
      domain: [..._baseFilter, ['state', '=', 'Hold']],
      icon: Icons.pause_circle_outline,
      color: const Color(0xFF8B5CF6),
    ),
  ];

  // Fixed vivid palette cycled across chart categories (hostels, ranks)
  // whose count/order isn't known ahead of time.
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

  static const List<dynamic> _validatedFilter = [
    ..._baseFilter,
    ['state', '=', 'Validated By Admin'],
  ];

  static const List<String> _ipccBucketLabels = [
    '0-20%',
    '20-40%',
    '40-60%',
    '60-80%',
    '80-100%',
  ];

  late Future<List<int>> _counts;
  late Future<_AnalyticsData> _analytics;

  @override
  void initState() {
    super.initState();
    _counts = _fetchAllCounts();
    _analytics = _fetchAnalytics();
  }

  Color _paletteColor(int i) => _palette[i % _palette.length];

  Future<int> _fetchCount(List<dynamic> domain) async {
    final result = await widget.client.callKw({
      'model': 'student.application',
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });
    return result as int;
  }

  Future<List<int>> _fetchAllCounts() async {
    try {
      return await Future.wait([
        _fetchCount(_baseFilter),
        ..._secondaryTiles.map((t) => _fetchCount(t.domain)),
      ]);
    } catch (e) {
      print('Error fetching admission dashboard counts: $e');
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

  /// Server-side aggregation via `read_group` — counts validated
  /// applications by [field], sorted highest-first. When
  /// [excludeUnspecified] is true, the group for records with no value set
  /// on [field] is dropped entirely rather than shown as "Unspecified".
  Future<List<_CategoryCount>> _fetchGroupCounts(
    String field, {
    bool excludeUnspecified = false,
  }) async {
    final result = await widget.client.callKw({
      'model': 'student.application',
      'method': 'read_group',
      'args': [
        _validatedFilter,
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

  /// Buckets validated applications' `ipcc_average` into 5 20-point-wide
  /// ranges and computes the overall mean.
  Future<({List<int> buckets, double average})> _fetchIpccStats() async {
    final rows = await widget.client.callKw({
      'model': 'student.application',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': _validatedFilter,
        'fields': ['ipcc_average'],
        'limit': 1000,
      },
    });

    final values = <double>[];
    for (final r in rows) {
      final v = r['ipcc_average'];
      if (v != null && v != false) {
        values.add((v as num).toDouble());
      }
    }

    final buckets = List<int>.filled(_ipccBucketLabels.length, 0);
    for (final v in values) {
      var idx = (v / 20).floor();
      if (idx < 0) idx = 0;
      if (idx >= buckets.length) idx = buckets.length - 1;
      buckets[idx]++;
    }

    final average =
        values.isEmpty ? 0.0 : values.reduce((a, b) => a + b) / values.length;
    return (buckets: buckets, average: average);
  }

  Future<_AnalyticsData> _fetchAnalytics() async {
    try {
      final hostelFuture = _fetchGroupCounts('hostel_name');
      final rankFuture = _fetchGroupCounts('ipc_inter_rank', excludeUnspecified: true);
      final ipccFuture = _fetchIpccStats();

      final hostelCounts = await hostelFuture;
      final rankCounts = await rankFuture;
      final ipcc = await ipccFuture;

      return _AnalyticsData(
        hostelCounts: hostelCounts,
        rankCounts: rankCounts,
        ipccBuckets: ipcc.buckets,
        ipccAverage: ipcc.average,
      );
    } catch (e) {
      print('Error fetching admission analytics: $e');
      rethrow;
    }
  }

  void _openList(BuildContext context, String title, List<dynamic> domain) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdmissionApplicationList(
          client: widget.client,
          title: title,
          domain: domain,
        ),
      ),
    );
  }

  Widget _buildTotalTile(BuildContext context, int count) {
    return InkWell(
      onTap: () => _openList(context, 'Total Application Registered', _baseFilter),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: AppColors.headerGradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withOpacity(0.30),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(
            children: [
              Positioned(
                right: -26,
                top: -26,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.10),
                  ),
                ),
              ),
              Positioned(
                right: 40,
                bottom: -36,
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.08),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.assignment_turned_in_outlined,
                          size: 26, color: Colors.white),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Total Application Registered',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '$count',
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios, color: Colors.white70, size: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatTile(BuildContext context, _Tile tile, int count) {
    return InkWell(
      onTap: () => _openList(context, tile.title, tile.domain),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [tile.color, tile.color.withOpacity(0.78)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: tile.color.withOpacity(0.32),
              blurRadius: 10,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.22),
                shape: BoxShape.circle,
              ),
              child: Icon(tile.icon, color: Colors.white, size: 16),
            ),
            const SizedBox(height: 8),
            Text(
              tile.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '$count',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),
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
              Icon(icon, size: 18, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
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
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Text(
            '$count',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBarLegendCard({
    required String title,
    required IconData icon,
    required List<_CategoryCount> data,
  }) {
    if (data.isEmpty) {
      return _analyticsCard(
        title: title,
        icon: icon,
        child: const EmptyState(
            message: 'No validated applications yet', icon: Icons.bar_chart_outlined),
      );
    }

    final top = data.take(8).toList();
    final maxCount =
        top.map((e) => e.count).reduce((a, b) => a > b ? a : b).toDouble();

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
          for (var i = 0; i < top.length; i++)
            _legendRow(_paletteColor(i), top[i].label, top[i].count),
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

  /// Ranked horizontal-bar list — deliberately a different chart shape
  /// from the vertical [BarChart]s used elsewhere on this screen, and a
  /// more natural fit for an inherently ordered category like rank.
  Widget _buildRankedBarCard({
    required String title,
    required IconData icon,
    required List<_CategoryCount> data,
  }) {
    if (data.isEmpty) {
      return _analyticsCard(
        title: title,
        icon: icon,
        child: const EmptyState(
            message: 'No validated applications yet', icon: Icons.leaderboard_outlined),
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
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${data[i].count}',
                        style: TextStyle(
                          fontSize: 13,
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

  Widget _buildIpccCard(List<int> buckets, double average) {
    final maxCount = buckets.isEmpty
        ? 1.0
        : buckets.reduce((a, b) => a > b ? a : b).toDouble();

    return _analyticsCard(
      title: 'IPCC Average Distribution',
      icon: Icons.trending_up_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.percent_outlined, size: 15, color: AppColors.primaryDark),
                const SizedBox(width: 6),
                Text(
                  'Average: ${average.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDark,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 170,
            child: BarChart(
              BarChartData(
                maxY: maxCount == 0 ? 1 : maxCount * 1.25,
                barTouchData: BarTouchData(enabled: false),
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  leftTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (value, meta) {
                        final i = value.toInt();
                        if (i < 0 || i >= _ipccBucketLabels.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _ipccBucketLabels[i],
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < buckets.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: buckets[i].toDouble(),
                          color: _paletteColor(i),
                          width: 24,
                          borderRadius: BorderRadius.circular(6),
                        ),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Admission Dashboard')),
      body: AppScreenBackground(
        child: FutureBuilder<List<int>>(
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
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: const BoxDecoration(
                          gradient: AppColors.adminGradient,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.insights_outlined, size: 14, color: Colors.white),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Level 1 (New Admission October- 2026)',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _buildTotalTile(context, counts[0]),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: const BoxDecoration(
                          gradient: AppColors.adminGradient,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.query_stats_outlined,
                            size: 14, color: Colors.white),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Validated Applications Analytics',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FutureBuilder<_AnalyticsData>(
                    future: _analytics,
                    builder: (context, analyticsSnapshot) {
                      if (analyticsSnapshot.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: LoadingView(),
                        );
                      } else if (analyticsSnapshot.hasError) {
                        return ErrorView(
                            message: 'Error loading analytics: ${analyticsSnapshot.error}');
                      }

                      final data = analyticsSnapshot.data!;
                      return Column(
                        children: [
                          _buildBarLegendCard(
                            title: 'Applications by Hostel',
                            icon: Icons.apartment_outlined,
                            data: data.hostelCounts,
                          ),
                          const SizedBox(height: 14),
                          _buildRankedBarCard(
                            title: 'IPC/Inter Rank Holders',
                            icon: Icons.military_tech_outlined,
                            data: data.rankCounts,
                          ),
                          const SizedBox(height: 14),
                          _buildIpccCard(data.ipccBuckets, data.ipccAverage),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [AppColors.primary, AppColors.primaryDark],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.grid_view_outlined, size: 14, color: Colors.white),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Status Breakdown',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: 1.02,
                    children: List.generate(
                      _secondaryTiles.length,
                      (i) => _buildStatTile(context, _secondaryTiles[i], counts[i + 1]),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
