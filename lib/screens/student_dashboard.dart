import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// "Student Dashboard" — an attractive, analytics-flavoured view of the
/// logged-in student's own `student.student` record (room/hostel
/// allocation, PCSDC status, fees structure, articleship details, etc.).
/// Reads from `student.student`, not `hostel.student` — nearly every
/// field this screen shows (student_name, hostel_name, room_no, gender,
/// date_of_birth, PCSDC dates, CA Final marks, etc.) only exists on
/// `student.student`; `hostel.student` carries a much smaller, mostly
/// non-overlapping set of fields.
///
/// Matched by email: the logged-in user's `res.users` login is compared
/// against `student.student.student_application_email_id`.
class StudentDashboardScreen extends StatefulWidget {
  final OdooClient client;

  const StudentDashboardScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends State<StudentDashboardScreen> {
  late Future<Map<String, dynamic>?> _studentFuture;

  static const _fields = [
    'student_code',
    'year',
    'current_term',
    'room_no',
    'student_name',
    'hostel_name',
    'student_application_email_id',
    'father_mobile_no',
    'student_mobile_no',
    'fees_structure',
    'fees_structure_2',
    'psdc_completed_date',
    'psdc_completed',
    'pcsdc_month_year',
    'x_faculty_name',
    'pcsdc_certificate_issued_date',
    'pcsdc_certificate_issued',
    'gender',
    'student_age',
    'student_blood_group',
    'date_of_birth',
    'application_date',
    'form_no',
    'seat_type',
    'donor_name',
    'donor_folio_no',
    'hostel_admission_type',
    'standard_id',
    'articlship_registration_no',
    'working_with_current_ca_from_date',
    'working_with_current_ca_to_date',
    'firm_name',
    'ca_firm_email_id',
    'name_of_principal_chartered_account',
    'principal_ca_mobile_no',
    'educational_year_from_date',
    'educational_year_to_date',
    'ca_final_group_one_month',
    'ca_final_group_one_year',
    'ca_final_group_two_month',
    'ca_final_group_two_year',
    'student_pan_card_no',
    'correspondance_address',
    'personal_pincode',
    'state',
  ];

  @override
  void initState() {
    super.initState();
    _studentFuture = _fetchStudent();
  }

  /// Matches by email: fetch the logged-in user's login, then find the
  /// `student.student` row whose `student_application_email_id` matches
  /// it. (`student.student` does have a direct `student_application_user_id`
  /// field and a `user_id` many2one, but email-matching is kept here
  /// since it's already confirmed working and avoids yet another
  /// field-name assumption.)
  Future<Map<String, dynamic>?> _fetchStudent() async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return null;

    final userRows = await widget.client.callKw({
      'model': 'res.users',
      'method': 'read',
      'args': [
        [userId],
      ],
      'kwargs': {
        'fields': ['login', 'email'],
      },
    });
    if (userRows.isEmpty) return null;
    final login = (userRows[0]['login'] ?? '').toString();
    final email = (userRows[0]['email'] ?? '').toString();
    final matchEmail = login.isNotEmpty ? login : email;
    if (matchEmail.isEmpty) return null;

    final response = await widget.client.callKw({
      'model': 'student.student',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['student_application_email_id', '=ilike', matchEmail],
        ],
        'fields': _fields,
        'order': 'id desc',
        'limit': 1,
      },
    });

    return response.isNotEmpty ? response[0] as Map<String, dynamic> : null;
  }

  /// Odoo many2one/selection-style values come back as `[id, name]`; plain
  /// fields come back as their raw value, and empty fields as `false`.
  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  bool _has(dynamic v) => _val(v).isNotEmpty;

  String _initials(String name) {
    if (name.isEmpty) return '?';
    final parts = name.trim().split(RegExp(r'\s+'));
    final first = parts.first.isNotEmpty ? parts.first[0] : '';
    final last = parts.length > 1 && parts.last.isNotEmpty ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }

  Widget _section(String title, IconData icon, List<Widget> rows) {
    final visibleRows = rows.whereType<DetailRow>().toList();
    if (visibleRows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionBanner(title: title, icon: icon, margin: EdgeInsets.zero),
          const SizedBox(height: 10),
          AppCard(
            margin: EdgeInsets.zero,
            child: Column(children: rows),
          ),
        ],
      ),
    );
  }

  DetailRow? _row(IconData icon, String label, dynamic value) {
    if (!_has(value)) return null;
    return DetailRow(icon: icon, label: label, value: _val(value));
  }

  List<Widget> _clean(List<DetailRow?> rows) => rows.whereType<DetailRow>().toList();

  /// Donut chart of how many of the profile's key fields are actually
  /// filled in — a quick "how complete is my record" glance.
  Widget _buildCompletionCard(Map<String, dynamic> a) {
    final filled = _fields.where((f) => _has(a[f])).length;
    final total = _fields.length;
    final pct = total == 0 ? 0.0 : (filled / total * 100);
    const filledColor = Color(0xFF2FB170);
    const missingColor = Color(0xFFE3ECF3);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: AppColors.primary.withOpacity(0.10), blurRadius: 12, offset: const Offset(0, 6)),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            height: 110,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    sectionsSpace: 2,
                    centerSpaceRadius: 36,
                    sections: [
                      PieChartSectionData(
                        value: filled.toDouble(),
                        color: filledColor,
                        radius: 18,
                        showTitle: false,
                      ),
                      PieChartSectionData(
                        value: (total - filled).toDouble(),
                        color: missingColor,
                        radius: 18,
                        showTitle: false,
                      ),
                    ],
                  ),
                ),
                Text('${pct.round()}%',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Profile Completeness',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                const SizedBox(height: 8),
                Text('$filled of $total fields filled in',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(width: 10, height: 10, decoration: const BoxDecoration(color: filledColor, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    const Text('Filled', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                    const SizedBox(width: 14),
                    Container(width: 10, height: 10, decoration: const BoxDecoration(color: missingColor, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    const Text('Missing', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Bar chart summarising the four key checklist items (PCSDC completed,
  /// PCSDC certificate issued, fees structure set, room allotted) as a
  /// Done vs Pending glance.
  Widget _buildStatusChart(Map<String, dynamic> a) {
    final items = <String, bool>{
      'PCSDC': _has(a['psdc_completed']),
      'Certificate': _has(a['pcsdc_certificate_issued']),
      'Fees': _has(a['fees_structure']) || _has(a['fees_structure_2']),
      'Room': _has(a['room_no']),
    };
    final labels = items.keys.toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: AppColors.primary.withOpacity(0.10), blurRadius: 12, offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.checklist_outlined, size: 18, color: AppColors.primaryDark),
              SizedBox(width: 8),
              Text('Checklist Status',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 150,
            child: BarChart(
              BarChartData(
                maxY: 1.2,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, meta) {
                        final i = value.toInt();
                        if (i < 0 || i >= labels.length) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(labels[i],
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (int i = 0; i < labels.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: items[labels[i]]! ? 1 : 0.12,
                          width: 28,
                          borderRadius: BorderRadius.circular(6),
                          color: items[labels[i]]! ? AppColors.success : AppColors.danger,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 14,
            children: [
              _dot(AppColors.success, 'Done'),
              _dot(AppColors.danger, 'Pending'),
            ],
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _dot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Student Dashboard')),
      body: AppScreenBackground(
        child: FutureBuilder<Map<String, dynamic>?>(
          future: _studentFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView(label: 'Loading your dashboard...');
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            } else if (snapshot.data == null) {
              return const EmptyState(
                message: 'No hostel student record found for your account',
                icon: Icons.person_outline,
              );
            }

            final a = snapshot.data!;
            final name = _val(a['student_name']);

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Photo + name + hostel/room header.
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: AppColors.adminGradient,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primaryDark.withOpacity(0.30),
                          blurRadius: 16,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 42,
                          backgroundColor: Colors.white,
                          child: Text(
                            _initials(name),
                            style: const TextStyle(
                                fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          name.isEmpty ? 'Student' : name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                        if (_has(a['student_code'])) ...[
                          const SizedBox(height: 4),
                          Text('Student Code: ${_val(a['student_code'])}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (_has(a['hostel_name'])) StatusPill(label: _val(a['hostel_name'])),
                            if (_has(a['room_no']))
                              StatusPill(label: 'Room ${_val(a['room_no'])}', color: AppColors.accentGold),
                            if (_has(a['current_term']))
                              StatusPill(label: _val(a['current_term']), color: AppColors.primaryLight),
                          ],
                        ),
                        if (_has(a['form_no'])) ...[
                          const SizedBox(height: 8),
                          Text('Form No: ${_val(a['form_no'])}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  _buildCompletionCard(a),
                  const SizedBox(height: 16),
                  _buildStatusChart(a),
                  const SizedBox(height: 20),

                  _section('Admission & Room', Icons.meeting_room_outlined, _clean([
                    _row(Icons.date_range_outlined, 'Admission Term', a['year']),
                    _row(Icons.event_available_outlined, 'Current Term', a['current_term']),
                    _row(Icons.event_outlined, 'Application Date', a['application_date']),
                    _row(Icons.king_bed_outlined, 'Seat Type', a['seat_type']),
                    _row(Icons.assignment_ind_outlined, 'Admission Type', a['hostel_admission_type']),
                    _row(Icons.school_outlined, 'Standard', a['standard_id']),
                    _row(Icons.volunteer_activism_outlined, 'Donor Name', a['donor_name']),
                    _row(Icons.folder_outlined, 'Folio Number', a['donor_folio_no']),
                  ])),

                  _section('Personal Details', Icons.badge_outlined, _clean([
                    _row(Icons.wc_outlined, 'Gender', a['gender']),
                    _row(Icons.numbers_outlined, 'Age', a['student_age']),
                    _row(Icons.bloodtype_outlined, 'Blood Group', a['student_blood_group']),
                    _row(Icons.cake_outlined, 'Date of Birth', a['date_of_birth']),
                    _row(Icons.credit_card_outlined, 'PAN Card', a['student_pan_card_no']),
                  ])),

                  _section('Contact Details', Icons.contact_phone_outlined, _clean([
                    _row(Icons.email_outlined, 'Email', a['student_application_email_id']),
                    _row(Icons.phone_outlined, 'Student Mobile', a['student_mobile_no']),
                    _row(Icons.phone_outlined, "Father's Mobile", a['father_mobile_no']),
                    _row(Icons.home_outlined, 'Address', a['correspondance_address']),
                    _row(Icons.markunread_mailbox_outlined, 'Pincode', a['personal_pincode']),
                    _row(Icons.flag_outlined, 'State', a['state']),
                  ])),

                  _section('Fees Structure', Icons.currency_rupee_outlined, _clean([
                    _row(Icons.receipt_long_outlined, 'With GST', a['fees_structure']),
                    _row(Icons.receipt_outlined, 'Without GST', a['fees_structure_2']),
                  ])),

                  _section('PCSDC Status', Icons.verified_outlined, _clean([
                    _row(Icons.check_circle_outline, 'PCSDC Completed', a['psdc_completed']),
                    _row(Icons.event_outlined, 'Completed Date', a['psdc_completed_date']),
                    _row(Icons.calendar_month_outlined, 'Month/Year', a['pcsdc_month_year']),
                    _row(Icons.person_outline, 'Faculty Name', a['x_faculty_name']),
                    _row(Icons.workspace_premium_outlined, 'Certificate Issued', a['pcsdc_certificate_issued']),
                    _row(Icons.event_outlined, 'Certificate Issued Date', a['pcsdc_certificate_issued_date']),
                  ])),

                  _section('Articleship Details', Icons.work_history_outlined, _clean([
                    _row(Icons.numbers_outlined, 'Registration No.', a['articlship_registration_no']),
                    _row(Icons.apartment_outlined, 'Firm Name', a['firm_name']),
                    _row(Icons.email_outlined, 'Firm Email', a['ca_firm_email_id']),
                    _row(Icons.person_outline, 'Principal CA', a['name_of_principal_chartered_account']),
                    _row(Icons.phone_outlined, 'Principal CA Mobile', a['principal_ca_mobile_no']),
                    _row(Icons.date_range_outlined, 'Working From', a['working_with_current_ca_from_date']),
                    _row(Icons.date_range_outlined, 'Working To', a['working_with_current_ca_to_date']),
                    _row(Icons.school_outlined, 'Educational Year From', a['educational_year_from_date']),
                    _row(Icons.school_outlined, 'Educational Year To', a['educational_year_to_date']),
                    _row(Icons.looks_one_outlined, 'CA Final Group 1 Month', a['ca_final_group_one_month']),
                    _row(Icons.looks_one_outlined, 'CA Final Group 1 Year', a['ca_final_group_one_year']),
                    _row(Icons.looks_two_outlined, 'CA Final Group 2 Month', a['ca_final_group_two_month']),
                    _row(Icons.looks_two_outlined, 'CA Final Group 2 Year', a['ca_final_group_two_year']),
                  ])),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
