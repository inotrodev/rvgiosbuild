import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:untitled/services/app_config.dart';
import 'package:http/http.dart' as http;
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Full, read-only "Application Detail" view of one `student.application`
/// record — reached by tapping a row in an Admission Dashboard tile list
/// (e.g. "Validated By Admin"). Mirrors the full multi-page Odoo
/// application form, organised into tiles/tabs rather than one long page,
/// since the form itself has dozens of fields across many sections.
class ApplicationDetailScreen extends StatefulWidget {
  final OdooClient client;
  final int applicationId;

  const ApplicationDetailScreen({
    Key? key,
    required this.client,
    required this.applicationId,
  }) : super(key: key);

  @override
  State<ApplicationDetailScreen> createState() => _ApplicationDetailScreenState();
}

class _ApplicationDetailScreenState extends State<ApplicationDetailScreen> {
  static const List<String> _fields = [
    // Profile / header
    'student_image', 'username', 'email', 'name', 'middle_name', 'last_name',
    'state', 'form_no', 'application_type', 'hostel_name', 'current_term',
    'hostel_seat_type', 'mobile_no',
    // Personal details
    'date_of_birth', 'age', 'gender', 'blood_group', 'x_native_place',
    'pan_card_no', 'aadhar_card_no',
    // Contact / address
    'correspondance_address', 'personal_city', 'personal_district',
    'personal_state_name', 'personal_pincode',
    // Admission details
    'donor_name', 'folio_number', 'scholarship_required', 'scholarship_type',
    // Parent details
    'fathers_name', 'fathers_occupation', 'father_mobile_no', 'email_id_fathers',
    'mothers_name', 'mothers_occupation', 'mother_mobile_no', 'email_id_mothers',
    'gross_annual_income',
    // Local guardian
    'guardian_full_name', 'guardian_relationship_with_student', 'guardian_mobile_no',
    'guardian_email_id', 'guardian_working_comapany', 'guardian_address',
    'guardian_city', 'guardian_state',
    // Articleship
    'x_aarticleship_registration', 'articlship_registration_no', 'firm_name',
    'ca_firm_registration_no', 'ca_firm_address', 'name_of_principal_chartered_account',
    'principal_ca_mobile_no', 'principal_ca_email_id',
    'working_with_current_ca_from_date', 'working_with_current_ca_to_date',
    'educational_year_from_date', 'educational_year_to_date',
    // IPC/Inter academic results
    'grouponeobtainmarkstotal', 'grouptwoobtainmarkstotal', 'grouponetotalmarkstotal',
    'grouptwototalmarkstotal', 'grouponepercentage', 'grouptwopercentage',
    'ipcc_average', 'ipc_inter_rank', 'passed_single_attempt',
    'ca_final_group_one_month', 'ca_final_group_one_year',
    'ca_final_group_two_month', 'ca_final_group_two_year',
    // Recommendation
    'commitee_member_as_recommendation', 'commitee_member_id',
    'donor_as_recommendation', 'donor_id',
    'introducer_as_recommendation', 'introducer_name', 'introducer_address',
    'introducer_mobile_no', 'introducer_email_id',
    // Admission questionnaire
    'x_question_1', 'x_question_2', 'x_question_3', 'x_question_4', 'x_question_5',
    'x_question_6', 'x_question_7', 'x_question_8', 'x_question_9',
    // Interview assessment
    'x_basic_eligibilty', 'x_local_guardian', 'x_introducer_recommendation',
    'x_basis_interview_profile', 'interviewer_comments', 'interview_obtain_marks',
    'interviewer_mark_range', 'cgpa',
  ];

  static const List<MapEntry<String, String>> _questions = [
    MapEntry('x_question_1', 'Have you read the Rules and Regulations of RVG?'),
    MapEntry('x_question_2', 'Introduce yourself.'),
    MapEntry('x_question_3', 'What is your goal in life?'),
    MapEntry('x_question_4',
        'Do you have any prior experience of staying at a hostel? If yes, mention the hostel, location and duration.'),
    MapEntry('x_question_5', 'Can you speak / understand Marwari?'),
    MapEntry('x_question_6', 'Mention your interests and hobbies.'),
    MapEntry('x_question_7',
        'Have you received any scholarship, award or recognition? If yes, mention details.'),
    MapEntry('x_question_8', 'Any other skill?'),
    MapEntry('x_question_9',
        'Do you suffer from any health issue requiring medical attention? If yes, mention details.'),
  ];

  late Future<Map<String, dynamic>> _recordFuture;
  bool _downloadingPdf = false;

  @override
  void initState() {
    super.initState();
    _recordFuture = _fetchRecord();
  }

  Future<Map<String, dynamic>> _fetchRecord() async {
    final response = await widget.client.callKw({
      'model': 'student.application',
      'method': 'read',
      'args': [
        [widget.applicationId]
      ],
      'kwargs': {'fields': _fields},
    });
    return response[0] as Map<String, dynamic>;
  }

  /// Downloads and opens the same "Print Application" PDF the Odoo form's
  /// header button (`action id 1102`) generates. The report's technical
  /// name isn't known up front, so it's resolved dynamically via
  /// `ir.actions.report` rather than hardcoded — the download URL Odoo
  /// expects is `/report/pdf/<report_name>/<record_id>`.
  Future<void> _printApplication() async {
    setState(() => _downloadingPdf = true);
    try {
      final reportRows = await widget.client.callKw({
        'model': 'ir.actions.report',
        'method': 'read',
        'args': [
          [1102]
        ],
        'kwargs': {
          'fields': ['report_name'],
        },
      });
      if (reportRows.isEmpty || reportRows[0]['report_name'] == false) {
        throw Exception('Print Application report (action 1102) not found');
      }
      final reportName = reportRows[0]['report_name'].toString();

      final prefs = await SharedPreferences.getInstance();
      final sessionString = prefs.getString('odoo_session');
      if (sessionString == null) throw Exception('No session found');
      final session = OdooSession.fromJson(jsonDecode(sessionString));

      final url = '${AppConfig.baseUrl}/report/pdf/$reportName/${widget.applicationId}';
      final response = await http.get(
        Uri.parse(url),
        headers: {'Cookie': 'session_id=${session.id}'},
      );

      if (response.statusCode == 200) {
        final directory = await getExternalStorageDirectory();
        if (directory == null) throw Exception('No storage directory found');
        final file = File('${directory.path}/application_${widget.applicationId}.pdf');
        await file.writeAsBytes(response.bodyBytes);
        await OpenFile.open(file.path);
      } else {
        throw Exception('Download failed (${response.statusCode})');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open PDF: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingPdf = false);
    }
  }

  /// Odoo many2one/selection values come back as `[id, name]`; empty
  /// fields as `false`.
  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  bool _has(dynamic v) => _val(v).isNotEmpty;

  ImageProvider? _decodeImage(dynamic raw) {
    if (raw == null || raw == false) return null;
    try {
      return MemoryImage(base64Decode(raw.toString()));
    } catch (_) {
      return null;
    }
  }

  String _fullName(Map<String, dynamic> r) {
    final parts = [_val(r['name']), _val(r['middle_name']), _val(r['last_name'])]
        .where((p) => p.isNotEmpty);
    return parts.isEmpty ? _val(r['username']) : parts.join(' ');
  }

  String _recommendation(Map<String, dynamic> r) {
    if (r['commitee_member_as_recommendation'] == true) {
      return 'Committee Member — ${_val(r['commitee_member_id'])}';
    }
    if (r['donor_as_recommendation'] == true) {
      return 'Donor — ${_val(r['donor_id'])}';
    }
    if (r['introducer_as_recommendation'] == true) {
      return 'Introducer — ${_val(r['introducer_name'])}';
    }
    return '';
  }

  Widget _chip(String label) {
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.22),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.35)),
      ),
      child: Text(label,
          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );
  }

  /// A frosted-glass panel — translucent white over the vivid gradient
  /// backdrop, blurred so the colour behind bleeds through softly, with a
  /// colour-coded icon badge per section for a "colourful" look rather
  /// than every card reading the same flat white.
  Widget _glassPanel({required Color accentColor, required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.60),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.65), width: 1.2),
            boxShadow: [
              BoxShadow(color: accentColor.withOpacity(0.22), blurRadius: 20, offset: const Offset(0, 10)),
            ],
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required Color accentColor,
    required List<Widget> rows,
  }) {
    final visible = rows.whereType<DetailRow>().toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return _glassPanel(
      accentColor: accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [accentColor, accentColor.withOpacity(0.7)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(color: accentColor.withOpacity(0.4), blurRadius: 8, offset: const Offset(0, 3)),
                  ],
                ),
                child: Icon(icon, size: 16, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...rows,
        ],
      ),
    );
  }

  DetailRow? _row(String label, dynamic value) {
    if (!_has(value)) return null;
    return DetailRow(label: label, value: _val(value));
  }

  List<Widget> _clean(List<DetailRow?> rows) => rows.whereType<DetailRow>().toList();

  Widget _buildHeader(Map<String, dynamic> r) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF6C3EC9), Color(0xFFEC4899), Color(0xFFF59E0B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF6C3EC9).withOpacity(0.35), blurRadius: 20, offset: const Offset(0, 10)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            Positioned(
              right: -20,
              top: -30,
              child: Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.10)),
              ),
            ),
            Positioned(
              left: -20,
              bottom: -40,
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.08)),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withOpacity(0.6), width: 2.5),
                  ),
                  child: CircleAvatar(
                    radius: 42,
                    backgroundColor: Colors.white,
                    backgroundImage: _decodeImage(r['student_image']),
                    child: _decodeImage(r['student_image']) == null
                        ? const Icon(Icons.person, size: 44, color: AppColors.primary)
                        : null,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fullName(r),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(_val(r['email']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _chip(_val(r['state'])),
                          if (_has(r['form_no'])) _chip('Form ${_val(r['form_no'])}'),
                          if (_has(r['hostel_name'])) _chip(_val(r['hostel_name'])),
                          if (_has(r['ipc_inter_rank'])) _chip(_val(r['ipc_inter_rank'])),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileTab(Map<String, dynamic> r) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: 'Admission Details',
          icon: Icons.school_outlined,
          accentColor: const Color(0xFF1E9FE0),
          rows: _clean([
            _row('Application Type', r['application_type']),
            _row('Hostel', r['hostel_name']),
            _row('Admission Term', r['current_term']),
            _row('Seat Type', r['hostel_seat_type']),
            _row('Donor Name', r['donor_name']),
            _row('Folio Number', r['folio_number']),
            _row('Needs Scholarship', r['scholarship_required']),
            _row('Scholarship Type', r['scholarship_type']),
          ]),
        ),
        _sectionCard(
          title: 'Personal Details',
          icon: Icons.badge_outlined,
          accentColor: const Color(0xFFEC4899),
          rows: _clean([
            _row('Date of Birth', r['date_of_birth']),
            _row('Age', r['age']),
            _row('Gender', r['gender']),
            _row('Blood Group', r['blood_group']),
            _row('Native Place', r['x_native_place']),
            _row('PAN Card', r['pan_card_no']),
            _row('Aadhar Card', r['aadhar_card_no']),
          ]),
        ),
        _sectionCard(
          title: 'Contact Details',
          icon: Icons.contact_phone_outlined,
          accentColor: const Color(0xFF14B8A6),
          rows: _clean([
            _row('Mobile', r['mobile_no']),
            _row('Address', r['correspondance_address']),
            _row('City', r['personal_city']),
            _row('District', r['personal_district']),
            _row('State', r['personal_state_name']),
            _row('Pincode', r['personal_pincode']),
          ]),
        ),
      ],
    );
  }

  Widget _buildFamilyTab(Map<String, dynamic> r) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: 'Parent Details',
          icon: Icons.family_restroom_outlined,
          accentColor: const Color(0xFFF59E0B),
          rows: _clean([
            _row("Father's Name", r['fathers_name']),
            _row("Father's Occupation", r['fathers_occupation']),
            _row("Father's Mobile", r['father_mobile_no']),
            _row("Father's Email", r['email_id_fathers']),
            _row("Mother's Name", r['mothers_name']),
            _row("Mother's Occupation", r['mothers_occupation']),
            _row("Mother's Mobile", r['mother_mobile_no']),
            _row("Mother's Email", r['email_id_mothers']),
            _row('Annual Income', r['gross_annual_income']),
          ]),
        ),
        _sectionCard(
          title: 'Local Guardian',
          icon: Icons.shield_outlined,
          accentColor: const Color(0xFF8B5CF6),
          rows: _clean([
            _row('Name', r['guardian_full_name']),
            _row('Relationship', r['guardian_relationship_with_student']),
            _row('Mobile', r['guardian_mobile_no']),
            _row('Email', r['guardian_email_id']),
            _row('Company', r['guardian_working_comapany']),
            _row('Address', r['guardian_address']),
            _row('City', r['guardian_city']),
            _row('State', r['guardian_state']),
          ]),
        ),
      ],
    );
  }

  Widget _buildAcademicsTab(Map<String, dynamic> r) {
    final isArticled = _val(r['x_aarticleship_registration']).toLowerCase() == 'yes';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (isArticled)
          _sectionCard(
            title: 'Articleship Details',
            icon: Icons.work_history_outlined,
            accentColor: const Color(0xFF6366F1),
            rows: _clean([
              _row('Registration No.', r['articlship_registration_no']),
              _row('Firm Name', r['firm_name']),
              _row('CA Firm Reg. No.', r['ca_firm_registration_no']),
              _row('CA Firm Address', r['ca_firm_address']),
              _row('Principal CA', r['name_of_principal_chartered_account']),
              _row('Principal CA Mobile', r['principal_ca_mobile_no']),
              _row('Principal CA Email', r['principal_ca_email_id']),
              _row('Working From', r['working_with_current_ca_from_date']),
              _row('Working To', r['working_with_current_ca_to_date']),
              _row('Articleship Period From', r['educational_year_from_date']),
              _row('Articleship Period To', r['educational_year_to_date']),
            ]),
          ),
        _sectionCard(
          title: 'IPC/Inter Details',
          icon: Icons.school_outlined,
          accentColor: const Color(0xFF06B6D4),
          rows: _clean([
            _row('Group I Obtained/Total',
                _has(r['grouponeobtainmarkstotal'])
                    ? '${_val(r['grouponeobtainmarkstotal'])} / ${_val(r['grouponetotalmarkstotal'])}'
                    : ''),
            _row('Group II Obtained/Total',
                _has(r['grouptwoobtainmarkstotal'])
                    ? '${_val(r['grouptwoobtainmarkstotal'])} / ${_val(r['grouptwototalmarkstotal'])}'
                    : ''),
            _row('Group I %', _has(r['grouponepercentage']) ? '${_val(r['grouponepercentage'])}%' : ''),
            _row('Group II %', _has(r['grouptwopercentage']) ? '${_val(r['grouptwopercentage'])}%' : ''),
            _row('Average %', _has(r['ipcc_average']) ? '${_val(r['ipcc_average'])}%' : ''),
            _row('IPC/Inter Rank', r['ipc_inter_rank']),
            _row('Passed in Single Attempt', r['passed_single_attempt']),
          ]),
        ),
        _sectionCard(
          title: 'CA Final Exam',
          icon: Icons.event_note_outlined,
          accentColor: const Color(0xFFFB923C),
          rows: _clean([
            _row('Group 1 Month', r['ca_final_group_one_month']),
            _row('Group 1 Year', r['ca_final_group_one_year']),
            _row('Group 2 Month', r['ca_final_group_two_month']),
            _row('Group 2 Year', r['ca_final_group_two_year']),
          ]),
        ),
      ],
    );
  }

  Widget _buildRecommendationTab(Map<String, dynamic> r) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: 'Recommendation',
          icon: Icons.recommend_outlined,
          accentColor: const Color(0xFF10B981),
          rows: _clean([
            _row('Recommended By', _recommendation(r)),
            _row('Introducer Address', r['introducer_address']),
            _row('Introducer Mobile', r['introducer_mobile_no']),
            _row('Introducer Email', r['introducer_email_id']),
          ]),
        ),
      ],
    );
  }

  /// Returns the questionnaire card, or `null` if nothing's been answered
  /// yet — kept as a list-of-widgets builder (not a standalone ListView)
  /// so it can be combined with [_buildAssessmentSections] into a single
  /// scroll view for the "Interview" tab.
  Widget? _buildQuestionnaireSection(Map<String, dynamic> r) {
    final answered = _questions.where((q) => _has(r[q.key])).toList();
    if (answered.isEmpty) return null;
    const accentColor = Color(0xFFF43F5E);
    return _glassPanel(
      accentColor: accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [accentColor, Color(0xFFFB7185)]),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(color: accentColor.withOpacity(0.4), blurRadius: 8, offset: const Offset(0, 3)),
                  ],
                ),
                child: const Icon(Icons.quiz_outlined, size: 16, color: Colors.white),
              ),
              const SizedBox(width: 10),
              const Text('Admission Questionnaire',
                  style: TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            ],
          ),
          const SizedBox(height: 12),
          for (final q in answered) ...[
            Text(q.value,
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
            const SizedBox(height: 6),
            Text(_val(r[q.key]),
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildAssessmentSections(Map<String, dynamic> r) {
    return [
      _sectionCard(
        title: 'Interviewer Assessment',
        icon: Icons.fact_check_outlined,
        accentColor: const Color(0xFF7C3AED),
        rows: _clean([
          _row('Basic Eligibility', r['x_basic_eligibilty']),
          _row('Local Guardian', r['x_local_guardian']),
          _row('Introducer/Recommendation', r['x_introducer_recommendation']),
          _row('Overall Assessment', r['x_basis_interview_profile']),
          _row('Interviewer Comments', r['interviewer_comments']),
        ]),
      ),
      _sectionCard(
        title: 'Interview Marks',
        icon: Icons.grade_outlined,
        accentColor: AppColors.accentGold,
        rows: _clean([
          _row('Marks Range', r['interviewer_mark_range']),
          _row('Interview Obtain Marks', r['interview_obtain_marks']),
          _row('Academic %', _has(r['ipcc_average']) ? '${_val(r['ipcc_average'])}%' : ''),
          _row('CGPA', r['cgpa']),
        ]),
      ),
    ];
  }

  Widget _buildInterviewTab(Map<String, dynamic> r) {
    final questionnaire = _buildQuestionnaireSection(r);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (questionnaire != null) questionnaire,
        ..._buildAssessmentSections(r),
      ],
    );
  }

  /// A vivid, multi-colour gradient backdrop with a few soft blurred
  /// colour blobs — the "canvas" the frosted-glass cards sit on. Without
  /// a colourful backdrop the glass blur effect on the cards has nothing
  /// to actually show through, so this replaces the plain light-blue
  /// [AppScreenBackground] used elsewhere in the app.
  Widget _vividBackground({required Widget child}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF2D1B69), Color(0xFF6C3EC9), Color(0xFF1E9FE0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -60,
            top: 40,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Container(
                width: 220,
                height: 220,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFEC4899).withOpacity(0.35)),
              ),
            ),
          ),
          Positioned(
            left: -80,
            top: 260,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Container(
                width: 200,
                height: 200,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFF59E0B).withOpacity(0.30)),
              ),
            ),
          ),
          Positioned(
            right: -50,
            bottom: 40,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Container(
                width: 180,
                height: 180,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF10B981).withOpacity(0.28)),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _recordFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(title: const Text('Application Detail')),
            body: _vividBackground(
              child: const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            ),
          );
        } else if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Application Detail')),
            body: _vividBackground(
              child: ErrorView(message: 'Error: ${snapshot.error}'),
            ),
          );
        }

        final r = snapshot.data!;
        final canPrint = _val(r['state']) == 'Validated By Admin';

        return Scaffold(
          appBar: AppBar(
            title: const Text('Application Detail'),
            actions: [
              if (canPrint)
                IconButton(
                  tooltip: 'View PDF',
                  icon: _downloadingPdf
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.picture_as_pdf_outlined),
                  onPressed: _downloadingPdf ? null : _printApplication,
                ),
            ],
          ),
          body: _vividBackground(
            child: SafeArea(
              child: DefaultTabController(
                length: 5,
                child: Column(
                  children: [
                    _buildHeader(r),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.55),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white.withOpacity(0.6)),
                          ),
                          child: TabBar(
                            isScrollable: true,
                            labelColor: AppColors.primaryDark,
                            unselectedLabelColor: AppColors.textSecondary,
                            indicatorColor: AppColors.primary,
                            indicatorWeight: 3,
                            labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                            unselectedLabelStyle:
                                const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                            tabs: const [
                              Tab(icon: Icon(Icons.badge_outlined, size: 18), text: 'Profile'),
                              Tab(icon: Icon(Icons.family_restroom_outlined, size: 18), text: 'Family'),
                              Tab(icon: Icon(Icons.school_outlined, size: 18), text: 'Academics'),
                              Tab(
                                  icon: Icon(Icons.recommend_outlined, size: 18),
                                  text: 'Recommendation'),
                              Tab(icon: Icon(Icons.quiz_outlined, size: 18), text: 'Interview'),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _buildProfileTab(r),
                          _buildFamilyTab(r),
                          _buildAcademicsTab(r),
                          _buildRecommendationTab(r),
                          _buildInterviewTab(r),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
