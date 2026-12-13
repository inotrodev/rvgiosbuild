import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/admission_dashboard.dart';
import 'package:untitled/screens/dashboard_visuals.dart';
import 'package:untitled/screens/management_record_list.dart';
import 'package:untitled/services/branch_filter.dart';
import 'package:untitled/services/dashboard_engine.dart';
import 'package:untitled/services/erp_dashboard_defs.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Hub listing every ERP report dashboard.
class ErpReportsHubScreen extends StatelessWidget {
  final OdooClient client;

  const ErpReportsHubScreen({Key? key, required this.client}) : super(key: key);

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  Widget _card(BuildContext context, DashSpec spec, {Widget? screen}) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _open(context, screen ?? AnalyticsDashboardScreen(client: client, spec: spec)),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: spec.gradient, begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
                color: spec.gradient.last.withOpacity(0.30),
                blurRadius: 14,
                offset: const Offset(0, 8)),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.22), borderRadius: BorderRadius.circular(14)),
              child: Icon(spec.icon, color: Colors.white, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(spec.title,
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white)),
                  const SizedBox(height: 3),
                  Text(spec.subtitle,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white70)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.white, size: 26),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // New Admission Registration already has its own dashboard with charts.
    const newAdmission = DashSpec(
      id: 'new_admission',
      title: 'New Admission Registration Report',
      subtitle: 'OCT 2026 applications, approvals and rank analytics',
      icon: Icons.how_to_reg_outlined,
      gradient: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
    );

    return Scaffold(
      appBar: AppBar(title: const Text('ERP Report Dashboards')),
      body: AppScreenBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            const AppSectionBanner(
              title: 'ERP Report Dashboards',
              icon: Icons.insights_outlined,
              margin: EdgeInsets.only(top: 8, bottom: 14),
            ),
            for (final spec in [
              ErpDashboards.studentsReport,
              ErpDashboards.currentList,
              ErpDashboards.blazer,
              ErpDashboards.pcsdc,
              ErpDashboards.lgKyc,
              ErpDashboards.donor,
              ErpDashboards.membership,
              ErpDashboards.alumni,
            ]) ...[
              _card(context, spec),
              const SizedBox(height: 12),
            ],
            _card(context, newAdmission, screen: AdmissionDashboardScreen(client: client)),
          ],
        ),
      ),
    );
  }
}

/// One data-driven analytics dashboard.
class AnalyticsDashboardScreen extends StatefulWidget {
  final OdooClient client;
  final DashSpec spec;

  const AnalyticsDashboardScreen({Key? key, required this.client, required this.spec})
      : super(key: key);

  @override
  State<AnalyticsDashboardScreen> createState() => _AnalyticsDashboardScreenState();
}

class _AnalyticsDashboardScreenState extends State<AnalyticsDashboardScreen> {
  late Future<DashData> _future;
  List<BranchOption> _branches = [];
  int? _branchId;

  Future<DashData> _build() =>
      DashEngine(widget.client, branchId: _branchId).build(widget.spec);

  @override
  void initState() {
    super.initState();
    _future = _build();
    BranchFilter.load(widget.client).then((list) {
      if (mounted) setState(() => _branches = list);
    });
  }

  void _refresh() => setState(() => _future = _build());

  void _pickBranch(int? id) {
    if (id == _branchId) return;
    setState(() {
      _branchId = id;
      _future = _build();
    });
  }

  // ---- drill-down ------------------------------------------------------

  void _drill(String title, String model, List<dynamic> domain) {
    final isStudent = model == 'student.student';
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManagementRecordList(
          client: widget.client,
          title: title,
          model: model,
          domain: domain,
          fields: isStudent
              ? const [
                  'student_name',
                  'student_code',
                  'hostel_name',
                  'room_no',
                  'student_mobile_no',
                  'gender',
                ]
              : const ['display_name'],
          order: isStudent ? 'student_name' : 'id desc',
          titleOf: (r) => isStudent
              ? odooText(r['student_name'], fallback: odooText(r['display_name']))
              : odooText(r['display_name']),
          rowsOf: (r) => isStudent
              ? [
                  RecordRow(Icons.badge_outlined, 'Code', odooText(r['student_code'])),
                  RecordRow(Icons.apartment_outlined, 'Hostel', odooText(r['hostel_name'])),
                  RecordRow(Icons.meeting_room_outlined, 'Room', odooText(r['room_no'])),
                  RecordRow(Icons.phone_outlined, 'Mobile', odooText(r['student_mobile_no'])),
                  RecordRow(Icons.wc_outlined, 'Gender', odooText(r['gender'])),
                ]
              : const [],
        ),
      ),
    );
  }

  // ---- layout ----------------------------------------------------------

  Widget _sectionTitle(String text, IconData icon) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.primaryDark),
            const SizedBox(width: 8),
            Text(text,
                style: const TextStyle(
                    fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    return Scaffold(
      appBar: AppBar(title: Text(spec.title)),
      body: AppScreenBackground(
        child: Column(
          children: [
            // Kept outside the FutureBuilder so it stays on screen while a
            // new branch's numbers load.
            if (_branches.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: BranchChips(
                  branches: _branches,
                  selectedId: _branchId,
                  onChanged: _pickBranch,
                ),
              ),
            Expanded(child: _buildBody(spec)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(DashSpec spec) {
    return FutureBuilder<DashData>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const LoadingView(label: 'Building dashboard...');
            }
            if (snap.hasError) {
              return ErrorView(message: friendlyError(snap.error, maxLength: 320));
            }
            final d = snap.data!;

            return RefreshIndicator(
              onRefresh: () async {
                _refresh();
                await _future;
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                children: [
                  DashHero(
                    title: spec.title,
                    subtitle: spec.subtitle,
                    icon: spec.icon,
                    gradient: spec.gradient,
                    headlineLabel: spec.headlineLabel,
                    value: d.heroValue.round(),
                    ratio: d.heroRatio,
                    ratioLabel: d.heroRatioLabel,
                    onTap: () {
                      final headline = spec.headlineTile == null
                          ? null
                          : d.kpis.where((k) => k.label == spec.headlineTile).toList();
                      if (headline != null && headline.isNotEmpty && headline.first.drillable) {
                        _drill(spec.headlineLabel, headline.first.model, headline.first.domain);
                      } else if (headline == null) {
                        _drill(spec.headlineLabel, d.model, d.baseDomain);
                      }
                    },
                  ),
                  for (final note in d.notes)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline, size: 18, color: AppColors.warning),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(note,
                                style: const TextStyle(
                                    fontSize: 12.5, color: AppColors.textPrimary)),
                          ),
                        ],
                      ),
                    ),
                  if (d.kpis.isNotEmpty) ...[
                    _sectionTitle('Key numbers', Icons.speed_outlined),
                    KpiGrid(
                      kpis: d.kpis,
                      total: d.total,
                      onTap: (k) {
                        if (k.drillable) _drill(k.label, k.model, k.domain);
                      },
                    ),
                  ],
                  if (d.trackers.isNotEmpty) ...[
                    _sectionTitle('Progress trackers', Icons.track_changes_outlined),
                    for (final t in d.trackers) ...[
                      TrackerCard(
                        tracker: t,
                        onDoneTap: () => _drill('${t.label} · Done', t.model, t.doneDomain),
                        onPendingTap: () => _drill('${t.label} · Pending', t.model, t.restDomain),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  if (d.stacks.isNotEmpty) ...[
                    _sectionTitle('Comparison', Icons.stacked_bar_chart),
                    for (final s in d.stacks) ...[
                      StackedBarCard(stack: s),
                      const SizedBox(height: 12),
                    ],
                  ],
                  if (d.categories.isNotEmpty) ...[
                    _sectionTitle('Analytics', Icons.pie_chart_outline),
                    for (final c in d.categories) ...[
                      CategoryChartCard(
                        title: c.title,
                        buckets: c.buckets,
                        onTap: (b) => _drill('${c.title}: ${b.label}', c.model, b.domain),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  if (d.trends.isNotEmpty) ...[
                    _sectionTitle('Trends', Icons.show_chart),
                    for (final t in d.trends) ...[
                      TrendCard(trend: t),
                      const SizedBox(height: 12),
                    ],
                  ],
                ],
              ),
            );
          },
    );
  }
}
