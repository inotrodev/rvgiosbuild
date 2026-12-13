import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/complaintdetailform.dart';
import 'package:untitled/screens/management_record_list.dart';
import 'package:untitled/screens/management_widgets.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Management "Complaint Dashboard" — total complaints, a count per status
/// and per complaint type. Every tile / legend row is clickable and opens
/// the matching complaints; tapping a complaint opens its full detail
/// (with Assign / Close / Reopen for hostel admins).
class ComplaintDashboardScreen extends StatefulWidget {
  final OdooClient client;

  const ComplaintDashboardScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<ComplaintDashboardScreen> createState() => _ComplaintDashboardScreenState();
}

class _ComplaintData {
  final int total;
  final int today;
  final List<GroupBucket> byState;
  final List<GroupBucket> byType;

  const _ComplaintData(this.total, this.today, this.byState, this.byType);
}

class _ComplaintDashboardScreenState extends State<ComplaintDashboardScreen> {
  static const String _model = 'student.complaint';
  late Future<_ComplaintData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_ComplaintData> _load() async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final results = await Future.wait([
      fetchCount(widget.client, _model, []),
      fetchCount(widget.client, _model, [
        ['complaint_date', '=', today]
      ]),
      fetchGroups(widget.client, _model, 'state'),
      fetchGroups(widget.client, _model, 'complaint_type'),
    ]);
    return _ComplaintData(
      results[0] as int,
      results[1] as int,
      results[2] as List<GroupBucket>,
      results[3] as List<GroupBucket>,
    );
  }

  void _refresh() => setState(() => _future = _load());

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
            'complaint_title',
            'hostel_user',
            'student_code',
            'hostel',
            'room',
            'complaint_type',
            'complaint_date',
            'state',
          ],
          order: 'complaint_date desc, id desc',
          titleOf: (r) {
            final title = odooText(r['complaint_title']);
            return title.isNotEmpty ? title : odooText(r['complaint_type']);
          },
          badgeOf: (r) => odooLabel(r['state']),
          rowsOf: (r) => [
            RecordRow(Icons.person_outline, 'Student', _student(r)),
            RecordRow(Icons.apartment_outlined, 'Hostel', odooText(r['hostel'])),
            RecordRow(Icons.meeting_room_outlined, 'Room', odooText(r['room'])),
            RecordRow(Icons.category_outlined, 'Type', odooText(r['complaint_type'])),
            RecordRow(Icons.calendar_today_outlined, 'Date', odooText(r['complaint_date'])),
          ],
          onTap: (context, r) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ComplaintDetailForm(
                  client: widget.client,
                  complaintId: r['id'] as int,
                ),
              ),
            ).then((_) => _refresh());
          },
        ),
      ),
    );
  }

  String _student(Map<String, dynamic> r) {
    final name = odooText(r['hostel_user']);
    final code = odooText(r['student_code']);
    if (name.isEmpty) return code;
    return code.isEmpty ? name : '$name ($code)';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Complaint Dashboard')),
      body: AppScreenBackground(
        child: FutureBuilder<_ComplaintData>(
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
                        title: 'Total Complaints',
                        value: '${data.total}',
                        icon: Icons.report_problem_outlined,
                        color: const Color(0xFFEF5350),
                        onTap: () => _openList('All Complaints', const []),
                      ),
                      DashTile(
                        title: 'Raised Today',
                        value: '${data.today}',
                        icon: Icons.today_outlined,
                        color: const Color(0xFF3B82F6),
                        onTap: () => _openList('Complaints Today', [
                          [
                            'complaint_date',
                            '=',
                            DateFormat('yyyy-MM-dd').format(DateTime.now())
                          ]
                        ]),
                      ),
                      for (var i = 0; i < data.byState.length; i++)
                        DashTile(
                          title: data.byState[i].label,
                          value: '${data.byState[i].count}',
                          icon: Icons.flag_outlined,
                          color: AppColors.statusColor(data.byState[i].label),
                          onTap: () => _openList(data.byState[i].label, data.byState[i].domain),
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
                    title: 'By Complaint Type',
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
