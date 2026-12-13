import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/management_record_list.dart';
import 'package:untitled/screens/management_widgets.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Management "Leave Dashboard" — who is on leave today, upcoming and
/// recent leave, plus a split by status and leave type. Every tile and
/// legend row is clickable and opens the matching leave requests.
class LeaveDashboardScreen extends StatefulWidget {
  final OdooClient client;

  const LeaveDashboardScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<LeaveDashboardScreen> createState() => _LeaveDashboardScreenState();
}

class _LeaveData {
  final int total;
  final int onLeaveToday;
  final int upcoming;
  final int past;
  final List<GroupBucket> byState;
  final List<GroupBucket> byType;

  const _LeaveData(
      this.total, this.onLeaveToday, this.upcoming, this.past, this.byState, this.byType);
}

class _LeaveDashboardScreenState extends State<LeaveDashboardScreen> {
  static const String _model = 'student.leave';
  late Future<_LeaveData> _future;

  String get _today => DateFormat('yyyy-MM-dd').format(DateTime.now());

  List<dynamic> get _onLeaveDomain => [
        ['from_date', '<=', _today],
        ['to_date', '>=', _today],
      ];
  List<dynamic> get _upcomingDomain => [
        ['from_date', '>', _today]
      ];
  List<dynamic> get _pastDomain => [
        ['to_date', '<', _today]
      ];

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_LeaveData> _load() async {
    final results = await Future.wait([
      fetchCount(widget.client, _model, []),
      fetchCount(widget.client, _model, _onLeaveDomain),
      fetchCount(widget.client, _model, _upcomingDomain),
      fetchCount(widget.client, _model, _pastDomain),
      fetchGroups(widget.client, _model, 'state'),
      fetchGroups(widget.client, _model, 'leave_type'),
    ]);
    return _LeaveData(
      results[0] as int,
      results[1] as int,
      results[2] as int,
      results[3] as int,
      results[4] as List<GroupBucket>,
      results[5] as List<GroupBucket>,
    );
  }

  void _refresh() => setState(() => _future = _load());

  String _student(Map<String, dynamic> r) {
    final name = odooText(r['hostel_user']);
    final code = odooText(r['student_code']);
    if (name.isEmpty) return code;
    return code.isEmpty ? name : '$name ($code)';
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
            'hostel_user',
            'student_code',
            'leave_type',
            'from_date',
            'to_date',
            'state',
          ],
          order: 'from_date desc, id desc',
          titleOf: _student,
          badgeOf: (r) => odooLabel(r['state']),
          rowsOf: (r) => [
            RecordRow(Icons.category_outlined, 'Leave Type', odooLabel(r['leave_type'])),
            RecordRow(Icons.calendar_today_outlined, 'From', _date(r['from_date'])),
            RecordRow(Icons.event_outlined, 'To', _date(r['to_date'])),
          ],
        ),
      ),
    );
  }

  String _date(dynamic v) {
    final s = odooText(v);
    final d = DateTime.tryParse(s);
    return d == null ? s : DateFormat('dd MMM yyyy').format(d);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Leave Dashboard')),
      body: AppScreenBackground(
        child: FutureBuilder<_LeaveData>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${friendlyError(snapshot.error)}');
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
                        title: 'Total Leave Requests',
                        value: '${data.total}',
                        icon: Icons.assignment_outlined,
                        color: const Color(0xFF3B82F6),
                        onTap: () => _openList('All Leave Requests', const []),
                      ),
                      DashTile(
                        title: 'On Leave Today',
                        value: '${data.onLeaveToday}',
                        icon: Icons.beach_access_outlined,
                        color: const Color(0xFFF59E0B),
                        onTap: () => _openList('On Leave Today', _onLeaveDomain),
                      ),
                      DashTile(
                        title: 'Upcoming',
                        value: '${data.upcoming}',
                        icon: Icons.upcoming_outlined,
                        color: const Color(0xFF10B981),
                        onTap: () => _openList('Upcoming Leave', _upcomingDomain),
                      ),
                      DashTile(
                        title: 'Past',
                        value: '${data.past}',
                        icon: Icons.history_outlined,
                        color: const Color(0xFF64748B),
                        onTap: () => _openList('Past Leave', _pastDomain),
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
                    title: 'By Leave Type',
                    icon: Icons.category_outlined,
                    buckets: data.byType,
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
