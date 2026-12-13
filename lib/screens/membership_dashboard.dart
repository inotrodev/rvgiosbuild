import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/management_record_list.dart';
import 'package:untitled/screens/management_widgets.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Management "Membership Dashboard" — built on Odoo's Membership app
/// (`membership.membership_line`): member counts by membership status plus
/// the active-today and expiring-soon figures. Every tile and legend row
/// is clickable and opens the matching membership lines.
class MembershipDashboardScreen extends StatefulWidget {
  final OdooClient client;

  const MembershipDashboardScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<MembershipDashboardScreen> createState() => _MembershipDashboardScreenState();
}

class _MembershipData {
  final int total;
  final int expiringSoon;
  final List<GroupBucket> byState;
  final List<GroupBucket> byPlan;

  const _MembershipData(this.total, this.expiringSoon, this.byState, this.byPlan);
}

class _MembershipDashboardScreenState extends State<MembershipDashboardScreen> {
  static const String _model = 'membership.membership_line';
  late Future<_MembershipData> _future;

  /// Odoo's membership status keys -> readable labels.
  static const Map<String, String> _stateLabels = {
    'none': 'Non Member',
    'canceled': 'Cancelled Member',
    'old': 'Old Member',
    'waiting': 'Waiting Member',
    'invoiced': 'Invoiced Member',
    'free': 'Free Member',
    'paid': 'Paid Member',
  };

  String _stateLabel(dynamic raw) {
    final key = odooText(raw);
    return _stateLabels[key] ?? odooLabel(raw);
  }

  List<dynamic> get _expiringDomain {
    final now = DateTime.now();
    final fmt = DateFormat('yyyy-MM-dd');
    return [
      ['date_to', '>=', fmt.format(now)],
      ['date_to', '<=', fmt.format(now.add(const Duration(days: 30)))],
    ];
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_MembershipData> _load() async {
    final results = await Future.wait([
      fetchCount(widget.client, _model, []),
      fetchCount(widget.client, _model, _expiringDomain),
      fetchGroups(widget.client, _model, 'state', labelOf: _stateLabel),
      fetchGroups(widget.client, _model, 'membership_id'),
    ]);
    return _MembershipData(
      results[0] as int,
      results[1] as int,
      results[2] as List<GroupBucket>,
      results[3] as List<GroupBucket>,
    );
  }

  void _refresh() => setState(() => _future = _load());

  String _date(dynamic v) {
    final s = odooText(v);
    final d = DateTime.tryParse(s);
    return d == null ? s : DateFormat('dd MMM yyyy').format(d);
  }

  void _openList(String title, List<dynamic> domain) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManagementRecordList(
          client: widget.client,
          title: title,
          model: _model,
          domain: domain,
          fields: const [
            'partner',
            'membership_id',
            'date_from',
            'date_to',
            'member_price',
            'state',
          ],
          order: 'date_to desc, id desc',
          titleOf: (r) => odooText(r['partner']),
          badgeOf: (r) => _stateLabel(r['state']),
          rowsOf: (r) => [
            RecordRow(Icons.card_membership_outlined, 'Membership', odooText(r['membership_id'])),
            RecordRow(Icons.calendar_today_outlined, 'From', _date(r['date_from'])),
            RecordRow(Icons.event_outlined, 'To', _date(r['date_to'])),
            RecordRow(Icons.payments_outlined, 'Price',
                r['member_price'] is num ? (r['member_price'] as num).toStringAsFixed(2) : ''),
          ],
        ),
      ),
    );
  }

  Color _stateColor(String label) {
    final l = label.toLowerCase();
    if (l.contains('paid')) return AppColors.success;
    if (l.contains('free')) return const Color(0xFF06B6D4);
    if (l.contains('waiting') || l.contains('invoiced')) return AppColors.warning;
    if (l.contains('cancel') || l.contains('non')) return AppColors.danger;
    return const Color(0xFF64748B);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Membership Dashboard')),
      body: AppScreenBackground(
        child: FutureBuilder<_MembershipData>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(
                message: 'Could not load memberships. Make sure the Odoo Membership app '
                    '(membership.membership_line) is installed and you have access.\n\n'
                    '${friendlyError(snapshot.error)}',
              );
            }
            final data = snapshot.data!;

            return RefreshIndicator(
              onRefresh: () async {
                _refresh();
                await _future;
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  DashGrid(
                    children: [
                      DashTile(
                        title: 'Total Memberships',
                        value: '${data.total}',
                        icon: Icons.card_membership_outlined,
                        color: const Color(0xFF3B82F6),
                        onTap: () => _openList('All Memberships', const []),
                      ),
                      DashTile(
                        title: 'Expiring in 30 Days',
                        value: '${data.expiringSoon}',
                        icon: Icons.timer_outlined,
                        color: const Color(0xFFF59E0B),
                        onTap: () => _openList('Expiring in 30 Days', _expiringDomain),
                      ),
                      for (final b in data.byState)
                        DashTile(
                          title: b.label,
                          value: '${b.count}',
                          icon: Icons.flag_outlined,
                          color: _stateColor(b.label),
                          onTap: () => _openList(b.label, b.domain),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  DistributionCard(
                    title: 'By Status',
                    icon: Icons.donut_large_outlined,
                    buckets: data.byState,
                    onBucketTap: (b) => _openList(b.label, b.domain),
                  ),
                  const SizedBox(height: 16),
                  DistributionCard(
                    title: 'By Membership Plan',
                    icon: Icons.category_outlined,
                    buckets: data.byPlan,
                    onBucketTap: (b) => _openList(b.label, b.domain),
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
