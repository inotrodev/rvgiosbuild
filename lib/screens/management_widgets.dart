import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';

/// Shared building blocks for the Management dashboards (Complaint, Leave,
/// Membership): a clickable gradient count tile, a `read_group` helper, and
/// a tappable distribution chart.

const List<Color> managementPalette = [
  Color(0xFF3B82F6),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFFEF4444),
  Color(0xFF0A7C82),
  Color(0xFF06B6D4),
  Color(0xFFEC4899),
  Color(0xFF64748B),
];

Color managementColor(int i) => managementPalette[i % managementPalette.length];

/// One bucket of a `read_group` result — its display label, record count
/// and the exact Odoo domain that selects its records (for drill-down).
class GroupBucket {
  final String label;
  final int count;
  final List<dynamic> domain;

  const GroupBucket(this.label, this.count, this.domain);
}

/// Groups [model] by [groupField] and returns one [GroupBucket] per value.
/// Uses the `__domain` Odoo hands back so tapping a bucket drills into
/// exactly the records that were counted.
Future<List<GroupBucket>> fetchGroups(
  OdooClient client,
  String model,
  String groupField, {
  List<dynamic> domain = const [],
  String Function(dynamic raw)? labelOf,
}) async {
  final rows = await client.callKw({
    'model': model,
    'method': 'read_group',
    'args': [],
    'kwargs': {
      'domain': domain,
      'fields': [groupField],
      'groupby': [groupField],
      'lazy': false,
    },
  });

  final buckets = <GroupBucket>[];
  for (final r in rows as List) {
    final raw = r[groupField];
    var label = labelOf != null ? labelOf(raw) : odooLabel(raw);
    if (label.isEmpty) label = 'Not set';
    final count = (r['__count'] ?? r['${groupField}_count'] ?? 0) as num;
    buckets.add(GroupBucket(label, count.toInt(), List<dynamic>.from(r['__domain'] ?? domain)));
  }
  return buckets;
}

Future<int> fetchCount(OdooClient client, String model, List<dynamic> domain) async {
  final result = await client.callKw({
    'model': model,
    'method': 'search_count',
    'args': [domain],
    'kwargs': {},
  });
  return result as int;
}

/// A clickable gradient tile showing a title and a big count.
class DashTile extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const DashTile({
    Key? key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [color, color.withOpacity(0.78)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: color.withOpacity(0.32), blurRadius: 10, offset: const Offset(0, 6)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration:
                      BoxDecoration(color: Colors.white.withOpacity(0.22), shape: BoxShape.circle),
                  child: Icon(icon, color: Colors.white, size: 16),
                ),
                const Spacer(),
                if (onTap != null)
                  const Icon(Icons.chevron_right, color: Colors.white70, size: 18),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white, height: 1.15),
            ),
            const SizedBox(height: 6),
            Text(value,
                style: const TextStyle(
                    fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
          ],
        ),
      ),
    );
  }
}

/// Two-column grid of [DashTile]s.
class DashGrid extends StatelessWidget {
  final List<Widget> children;

  const DashGrid({Key? key, required this.children}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.2,
      children: children,
    );
  }
}

/// A donut chart with a tappable legend — each legend row opens that
/// bucket's records.
class DistributionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<GroupBucket> buckets;
  final void Function(GroupBucket bucket) onBucketTap;

  const DistributionCard({
    Key? key,
    required this.title,
    required this.icon,
    required this.buckets,
    required this.onBucketTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final total = buckets.fold<int>(0, (s, b) => s + b.count);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: AppColors.primary.withOpacity(0.10), blurRadius: 12, offset: const Offset(0, 6)),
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
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (total == 0)
            const Text('No data yet', style: TextStyle(color: AppColors.textSecondary))
          else ...[
            Center(
              child: SizedBox(
                width: 150,
                height: 150,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    PieChart(
                      PieChartData(
                        sectionsSpace: 2,
                        centerSpaceRadius: 48,
                        sections: [
                          for (var i = 0; i < buckets.length; i++)
                            if (buckets[i].count > 0)
                              PieChartSectionData(
                                value: buckets[i].count.toDouble(),
                                color: managementColor(i),
                                radius: 24,
                                showTitle: false,
                              ),
                        ],
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$total',
                            style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary)),
                        const Text('Total',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < buckets.length; i++)
              InkWell(
                onTap: () => onBucketTap(buckets[i]),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  child: Row(
                    children: [
                      Container(
                          width: 10,
                          height: 10,
                          decoration:
                              BoxDecoration(color: managementColor(i), shape: BoxShape.circle)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(buckets[i].label,
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary)),
                      ),
                      Text('${buckets[i].count}',
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary)),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right, size: 18, color: AppColors.textSecondary),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
