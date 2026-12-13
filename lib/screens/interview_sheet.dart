import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Interview Sheet — the interviewer's working view of one application,
/// mirroring the "Interview Sheet" notebook page of the full Odoo
/// application form: a full read-only candidate profile (Profile,
/// Family, Academics, Recommendation — the same tabs as the admin's
/// Application Detail view), the editable admission questionnaire
/// answers, and the interviewer's own marks and comments, with the same
/// two actions the Odoo form exposes (`save_interview_details`,
/// `action_interview_approve`).
class InterviewSheetScreen extends StatefulWidget {
  final OdooClient client;
  final int applicationId;

  const InterviewSheetScreen({
    Key? key,
    required this.client,
    required this.applicationId,
  }) : super(key: key);

  @override
  State<InterviewSheetScreen> createState() => _InterviewSheetScreenState();
}

class _InterviewSheetScreenState extends State<InterviewSheetScreen>
    with SingleTickerProviderStateMixin {
  // Same violet family used across the Interviewer Dashboard flow, so
  // this screen reads as part of the same themed experience.
  static const Color _brandPurple = Color(0xFF8B5CF6);
  static const Color _brandPurpleDark = Color(0xFF6D3FC4);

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
    'interviewer_mark_range', 'cgpa', 'assigned_to',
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
  final Map<String, TextEditingController> _questionControllers = {
    for (final q in _questions) q.key: TextEditingController(),
  };
  final _marksController = TextEditingController();
  final _commentsController = TextEditingController();

  // Odoo defines these as Selection fields (fixed dropdown options), not
  // free text — confirmed from the backend form: Basic Eligibility, Local
  // Guardian and Introducer/Recommendation share one 3-value list, while
  // Overall Assessment has its own 2-value list.
  static const List<String> _eligibilityOptions = ['Eligible', 'Doubtful', 'Not Eligible'];
  static const List<String> _assessmentOptions = ['Recommended', 'Subject To Further Review'];

  String? _basicEligibility;
  String? _localGuardian;
  String? _introducerRecommendation;
  String? _overallAssessment;
  bool _saving = false;
  String _state = '';

  // CGPA is only ever recomputed by the `_interview_onchange` handler on
  // the Odoo side, which the web client triggers automatically when a
  // user edits `interview_obtain_marks` in the form. A direct RPC
  // `write()` (what this app does) never fires onchange handlers, and
  // Odoo's RPC layer refuses to call private (underscore-prefixed)
  // methods directly anyway — so the formula is replicated in Dart below
  // and written alongside the marks, rather than relying on the server
  // to recompute it. Values needed for the formula are cached here from
  // the initial fetch since `_collectEditableValues()` doesn't have
  // direct access to the loaded record map.
  double _ipccAverage = 0;
  int _ipcRank = 0;
  String _passedSingleAttempt = '';
  String? _cgpaDisplay;

  late Future<Map<String, dynamic>?> _userDetailsFuture;

  // Tab index of "Assessment & Marks" — Final Submit only makes sense to
  // show while the interviewer is actually on that tab, so this needs an
  // explicit TabController (rather than DefaultTabController) so the
  // Scaffold's bottomNavigationBar — a sibling of the tabs, not a
  // descendant — can react to the selected index.
  static const int _assessmentTabIndex = 5;
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _recordFuture = _fetchRecord();
    _userDetailsFuture = _fetchUserDetails();
    _tabController = TabController(length: 7, vsync: this)..addListener(() => setState(() {}));
  }

  // Shown as the "Assigned To" value in the Assessment & Marks tab
  // before the record has ever been saved — a preview of the res.users
  // this application will actually be assigned to, since
  // `_computeDerivedMarksFields` sets `assigned_to` to the logged-in
  // interviewer the same way Odoo's own onchange does.
  String _loggedInUserName = '';

  /// The logged-in interviewer's own name — shown in the top bar,
  /// consistent with how the Interviewer Dashboard shows it, and as the
  /// default "Assigned To" preview in the Assessment & Marks tab.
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
          'fields': ['name']
        },
      });
      if (response.isEmpty) return null;
      final user = response[0] as Map<String, dynamic>;
      if (mounted) setState(() => _loggedInUserName = _val(user['name']));
      return user;
    } catch (e) {
      print('Error fetching user details: $e');
      return null;
    }
  }

  @override
  void dispose() {
    for (final c in _questionControllers.values) {
      c.dispose();
    }
    _marksController.dispose();
    _commentsController.dispose();
    _tabController.dispose();
    super.dispose();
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
    final record = response[0] as Map<String, dynamic>;

    for (final q in _questions) {
      _questionControllers[q.key]!.text = _val(record[q.key]);
    }
    _marksController.text = _val(record['interview_obtain_marks']);
    _commentsController.text = _val(record['interviewer_comments']);
    _basicEligibility = _optionOrNull(_val(record['x_basic_eligibilty']), _eligibilityOptions);
    _localGuardian = _optionOrNull(_val(record['x_local_guardian']), _eligibilityOptions);
    _introducerRecommendation =
        _optionOrNull(_val(record['x_introducer_recommendation']), _eligibilityOptions);
    _overallAssessment =
        _optionOrNull(_val(record['x_basis_interview_profile']), _assessmentOptions);
    _state = _val(record['state']);
    _cgpaDisplay = _val(record['cgpa']);
    _ipccAverage = double.tryParse(_val(record['ipcc_average'])) ?? 0;
    _ipcRank = int.tryParse(_val(record['ipc_inter_rank'])) ?? 0;
    _passedSingleAttempt = _val(record['passed_single_attempt']);

    return record;
  }

  /// Replicates `_interview_onchange` exactly: 75/25 weighting between
  /// academic average and interview marks, a flat 75-base override for
  /// applicants with a positive IPC/Inter rank, and a 10-point penalty
  /// for not passing in a single attempt. Returns the fields Odoo's
  /// handler would have written — empty if marks are still 0, since the
  /// original only touches these fields inside its `if marks > 0` guard.
  Map<String, dynamic> _computeDerivedMarksFields(double marks) {
    if (marks <= 0) return {};

    var cgpa = (_ipccAverage * 0.75) + (marks * 0.25);
    if (_ipcRank > 0) {
      cgpa = 75 + (marks * 0.25);
    }
    if (_passedSingleAttempt == 'No') {
      cgpa = cgpa - 10;
    }

    final fields = <String, dynamic>{
      'interview_percentage': marks * 0.25,
      'total_group_obtain_mark': _ipccAverage,
      'cgpa': cgpa,
    };
    final userId = widget.client.sessionId?.userId;
    if (userId != null) fields['assigned_to'] = userId;
    return fields;
  }

  /// Odoo many2one values come back as `[id, name]`; empty fields as `false`.
  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  bool _has(dynamic v) => _val(v).isNotEmpty;

  /// Formats any numeric percentage/score field to exactly 2 decimal
  /// places (e.g. group percentages, IPCC average, CGPA) — falls back
  /// to the raw string if it isn't actually numeric.
  String _decimal2(dynamic v) {
    final s = _val(v);
    if (s.isEmpty) return '';
    final d = double.tryParse(s);
    if (d == null) return s;
    return d.toStringAsFixed(2);
  }

  /// Keeps the dropdown from crashing if the stored value doesn't match one
  /// of the known Selection options exactly (e.g. unset, or a stray legacy
  /// value) — falls back to unselected rather than throwing.
  String? _optionOrNull(String value, List<String> options) {
    return options.contains(value) ? value : null;
  }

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

  Map<String, dynamic> _collectEditableValues() {
    final marks = double.tryParse(_marksController.text.trim()) ?? 0;
    final values = <String, dynamic>{
      'interview_obtain_marks': marks,
      'interviewer_comments': _commentsController.text.trim(),
      'x_basic_eligibilty': _basicEligibility ?? false,
      'x_local_guardian': _localGuardian ?? false,
      'x_introducer_recommendation': _introducerRecommendation ?? false,
      'x_basis_interview_profile': _overallAssessment ?? false,
      ..._computeDerivedMarksFields(marks),
    };
    for (final q in _questions) {
      values[q.key] = _questionControllers[q.key]!.text.trim();
    }
    return values;
  }

  /// Mirrors `_interview_onchange`'s own guard (`> 100` raises
  /// `ValidationError`) — checked client-side so the interviewer gets
  /// immediate feedback instead of a round trip to the server.
  String? _marksValidationError() {
    final marks = double.tryParse(_marksController.text.trim()) ?? 0;
    if (marks > 100) return 'Interview marks cannot exceed 100.';
    return null;
  }

  /// Every field in the Assessment & Marks tab is mandatory except
  /// Interviewer Comments — checked client-side before Final Submit so
  /// the interviewer sees exactly what's missing instead of a generic
  /// server error.
  String? _requiredFieldsError() {
    final missing = <String>[];
    if (_basicEligibility == null) missing.add('Basic Eligibility');
    if (_localGuardian == null) missing.add('Local Guardian');
    if (_introducerRecommendation == null) missing.add('Introducer/Recommendation');
    if (_overallAssessment == null) missing.add('Overall Assessment');
    final marks = double.tryParse(_marksController.text.trim()) ?? 0;
    if (marks <= 0) missing.add('Interview Obtain Marks');
    if (missing.isEmpty) return null;
    return 'Please fill in: ${missing.join(', ')}';
  }

  Future<bool> _writeEditableValues() async {
    try {
      await widget.client.callKw({
        'model': 'student.application',
        'method': 'write',
        'args': [
          [widget.applicationId],
          _collectEditableValues(),
        ],
        'kwargs': {},
      });
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error saving: ${friendlyError(e)}')));
      }
      return false;
    }
  }

  Future<void> _finalSubmit() async {
    final rangeError = _marksValidationError();
    if (rangeError != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(rangeError)));
      return;
    }
    final missingError = _requiredFieldsError();
    if (missingError != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(missingError)));
      return;
    }

    setState(() => _saving = true);
    final ok = await _writeEditableValues();
    if (ok) {
      _refreshLocalCgpaDisplay();
      try {
        await widget.client.callKw({
          'model': 'student.application',
          'method': 'action_interview_approve',
          'args': [
            [widget.applicationId]
          ],
          'kwargs': {},
        });
        if (mounted) {
          // The Odoo web client shows its "rainbow man" celebration
          // effect after this same action_interview_approve call — this
          // is the Flutter equivalent, shown before returning to the
          // application list.
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            barrierColor: Colors.black54,
            builder: (_) => const _CelebrationDialog(),
          );
        }
        if (mounted) {
          Navigator.pop(context, true);
          return;
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('Error submitting: ${friendlyError(e)}')));
        }
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  /// Updates the on-screen CGPA immediately from the locally-computed
  /// value after a successful save, without a server round trip.
  void _refreshLocalCgpaDisplay() {
    final marks = double.tryParse(_marksController.text.trim()) ?? 0;
    final derived = _computeDerivedMarksFields(marks);
    if (derived.containsKey('cgpa') && mounted) {
      setState(() => _cgpaDisplay = derived['cgpa'].toString());
    }
  }

  Widget _chip(String label) {
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.18),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label,
          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );
  }

  /// Label text with a red "*" appended when [required] is true — used
  /// on every field in the Assessment & Marks tab except comments.
  Widget _fieldLabel(String label, bool required) {
    return RichText(
      text: TextSpan(
        style: const TextStyle(
            fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
        children: [
          TextSpan(text: label),
          if (required)
            const TextSpan(text: ' *', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _labeledDropdown(
    String label,
    String? value,
    List<String> options,
    ValueChanged<String?> onChanged, {
    bool isLast = false,
    bool required = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fieldLabel(label, required),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            value: value,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            hint: const Text('Select'),
            items: [
              for (final option in options) DropdownMenuItem(value: option, child: Text(option)),
            ],
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _labeledField(
    String label,
    TextEditingController controller, {
    int maxLines = 1,
    TextInputType? keyboardType,
    bool isLast = false,
    bool required = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fieldLabel(label, required),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            maxLines: maxLines,
            keyboardType: keyboardType,
            decoration: const InputDecoration(isDense: true),
          ),
        ],
      ),
    );
  }

  /// Section card with a colour-coded icon badge (instead of a flat grey
  /// icon), used for every card on this screen — read-only info and
  /// editable forms alike — so the whole sheet reads as vivid rather
  /// than a plain white list.
  Widget _sectionCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
    Color accentColor = _brandPurpleDark,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: accentColor.withOpacity(0.12), blurRadius: 16, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [accentColor, accentColor.withOpacity(0.75)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 17, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  /// A read-only info card that hides itself entirely if none of its
  /// rows have data, rather than showing an empty card with just a
  /// header.
  Widget _infoSectionCard({
    required String title,
    required IconData icon,
    required List<Widget?> rows,
    required Color accentColor,
  }) {
    final visible = rows.whereType<Widget>().toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return _sectionCard(title: title, icon: icon, accentColor: accentColor, children: visible);
  }

  /// Label/value row with the icon in its own colour-tinted circle badge
  /// (matching [color]) instead of a flat grey icon — every row across
  /// the read-only tabs uses this so the sheet reads as colourful rather
  /// than a plain list. Returns `null` (and is filtered out) when there's
  /// no value.
  Widget? _row(IconData icon, String label, dynamic value, {Color color = _brandPurpleDark}) {
    final v = _val(value);
    if (v.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 128,
            child: Text(label,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Text(v,
                style: const TextStyle(
                    color: AppColors.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  /// On wide/desktop screens, splits a list of section cards into two
  /// side-by-side columns instead of one long stack — the whole point
  /// being that an interviewer conducting a live interview can see as
  /// much of the candidate's profile as possible without scrolling. On
  /// narrow screens it's just a plain stacked column.
  Widget _responsiveSections(bool isWide, List<Widget> sections) {
    if (!isWide) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: sections);
    }
    final left = <Widget>[];
    final right = <Widget>[];
    for (var i = 0; i < sections.length; i++) {
      (i.isEven ? left : right).add(sections[i]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
      ],
    );
  }

  Widget _pillBadge(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }

  /// The headline "how did they do academically" card — three big,
  /// colour-coded stat numbers (Group I / Group II / Average %) instead
  /// of plain text rows, since this is the number an interviewer needs
  /// to weigh most heavily while assessing the candidate.
  Widget _buildAcademicSnapshot(Map<String, dynamic> r) {
    final group1 = _decimal2(r['grouponepercentage']);
    final group2 = _decimal2(r['grouptwopercentage']);
    final avg = _decimal2(r['ipcc_average']);
    final rank = _val(r['ipc_inter_rank']);
    final passedSingle = _val(r['passed_single_attempt']);

    Widget stat(String label, String value, List<Color> colors, IconData icon) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(color: colors.first.withOpacity(0.35), blurRadius: 12, offset: const Offset(0, 6)),
            ],
          ),
          child: Column(
            children: [
              Icon(icon, color: Colors.white, size: 22),
              const SizedBox(height: 8),
              Text(value.isEmpty ? '—' : '$value%',
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      );
    }

    return _sectionCard(
      title: 'Academic Snapshot',
      icon: Icons.insights_outlined,
      accentColor: _brandPurple,
      children: [
        Row(
          children: [
            stat('GROUP I %', group1, const [Color(0xFF3B82F6), Color(0xFF2563EB)], Icons.looks_one_outlined),
            const SizedBox(width: 12),
            stat('GROUP II %', group2, const [Color(0xFF10B981), Color(0xFF059669)], Icons.looks_two_outlined),
            const SizedBox(width: 12),
            stat('AVERAGE %', avg, const [_brandPurple, _brandPurpleDark], Icons.emoji_events_outlined),
          ],
        ),
        if (rank.isNotEmpty || passedSingle.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (rank.isNotEmpty)
                _pillBadge(Icons.leaderboard_outlined, 'IPC/Inter Rank: $rank', const Color(0xFFF59E0B)),
              if (passedSingle.isNotEmpty)
                _pillBadge(
                  Icons.check_circle_outline,
                  'Single Attempt: $passedSingle',
                  passedSingle.toLowerCase() == 'yes' ? AppColors.success : AppColors.danger,
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildHeader(Map<String, dynamic> r) {
    final isRankHolder = _has(r['ipc_inter_rank']);
    // Rank holders get a distinct gold accent — a different colour so
    // they stand out at a glance in the list of interviews.
    final borderColor = isRankHolder ? AppColors.accentGold : Colors.white.withOpacity(0.6);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isRankHolder
              ? const [_brandPurple, Color(0xFFB8860B)]
              : const [_brandPurple, _brandPurpleDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: _brandPurpleDark.withOpacity(0.30), blurRadius: 18, offset: const Offset(0, 9)),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: borderColor, width: 3),
            ),
            child: CircleAvatar(
              radius: 60,
              backgroundColor: Colors.white,
              backgroundImage: _decodeImage(r['student_image']),
              child: _decodeImage(r['student_image']) == null
                  ? const Icon(Icons.person, size: 62, color: _brandPurple)
                  : null,
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _fullName(r).toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                ),
                const SizedBox(height: 4),
                Text(_val(r['email']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (isRankHolder)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.accentGold,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.emoji_events, size: 14, color: AppColors.navy),
                            SizedBox(width: 5),
                            Text('RANK HOLDER',
                                style: TextStyle(
                                    color: AppColors.navy, fontSize: 11, fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ),
                    _chip(_val(r['state'])),
                    if (_has(r['form_no'])) _chip('Form ${_val(r['form_no'])}'),
                    if (_has(r['hostel_seat_type'])) _chip(_val(r['hostel_seat_type'])),
                    if (isRankHolder) _chip('Rank ${_val(r['ipc_inter_rank'])}'),
                    if (_has(r['ipcc_average'])) _chip('${_decimal2(r['ipcc_average'])}% Avg'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileTab(Map<String, dynamic> r, bool isWide) {
    final sections = [
      _infoSectionCard(
        title: 'Admission Details',
        icon: Icons.school_outlined,
        accentColor: _brandPurple,
        rows: [
          _row(Icons.category_outlined, 'Application Type', r['application_type'], color: _brandPurple),
          _row(Icons.apartment_outlined, 'Hostel', r['hostel_name'], color: _brandPurple),
          _row(Icons.calendar_month_outlined, 'Admission Term', r['current_term'], color: _brandPurple),
          _row(Icons.king_bed_outlined, 'Seat Type', r['hostel_seat_type'], color: _brandPurple),
          _row(Icons.volunteer_activism_outlined, 'Donor Name', r['donor_name'], color: _brandPurple),
          _row(Icons.folder_outlined, 'Folio Number', r['folio_number'], color: _brandPurple),
          _row(Icons.card_giftcard_outlined, 'Needs Scholarship', r['scholarship_required'], color: _brandPurple),
          _row(Icons.card_giftcard_outlined, 'Scholarship Type', r['scholarship_type'], color: _brandPurple),
        ],
      ),
      _infoSectionCard(
        title: 'Personal Details',
        icon: Icons.badge_outlined,
        accentColor: const Color(0xFFEC4899),
        rows: [
          _row(Icons.cake_outlined, 'Date of Birth', r['date_of_birth'], color: const Color(0xFFEC4899)),
          _row(Icons.numbers_outlined, 'Age', r['age'], color: const Color(0xFFEC4899)),
          _row(Icons.wc_outlined, 'Gender', r['gender'], color: const Color(0xFFEC4899)),
          _row(Icons.bloodtype_outlined, 'Blood Group', r['blood_group'], color: const Color(0xFFEC4899)),
          _row(Icons.place_outlined, 'Native Place', r['x_native_place'], color: const Color(0xFFEC4899)),
          _row(Icons.credit_card_outlined, 'PAN Card', r['pan_card_no'], color: const Color(0xFFEC4899)),
          _row(Icons.badge_outlined, 'Aadhar Card', r['aadhar_card_no'], color: const Color(0xFFEC4899)),
        ],
      ),
      _infoSectionCard(
        title: 'Contact Details',
        icon: Icons.contact_phone_outlined,
        accentColor: const Color(0xFF14B8A6),
        rows: [
          _row(Icons.phone_outlined, 'Mobile', r['mobile_no'], color: const Color(0xFF14B8A6)),
          _row(Icons.email_outlined, 'Email', r['email'], color: const Color(0xFF14B8A6)),
          _row(Icons.home_outlined, 'Address', r['correspondance_address'], color: const Color(0xFF14B8A6)),
          _row(Icons.location_city_outlined, 'City', r['personal_city'], color: const Color(0xFF14B8A6)),
          _row(Icons.map_outlined, 'District', r['personal_district'], color: const Color(0xFF14B8A6)),
          _row(Icons.flag_outlined, 'State', r['personal_state_name'], color: const Color(0xFF14B8A6)),
          _row(Icons.markunread_mailbox_outlined, 'Pincode', r['personal_pincode'], color: const Color(0xFF14B8A6)),
        ],
      ),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [_responsiveSections(isWide, sections)],
    );
  }

  Widget _buildFamilyTab(Map<String, dynamic> r, bool isWide) {
    final sections = [
      _infoSectionCard(
        title: 'Parent Details',
        icon: Icons.family_restroom_outlined,
        accentColor: const Color(0xFFF59E0B),
        rows: [
          _row(Icons.man_outlined, "Father's Name", r['fathers_name'], color: const Color(0xFFF59E0B)),
          _row(Icons.work_outline, "Father's Occupation", r['fathers_occupation'], color: const Color(0xFFF59E0B)),
          _row(Icons.phone_outlined, "Father's Mobile", r['father_mobile_no'], color: const Color(0xFFF59E0B)),
          _row(Icons.email_outlined, "Father's Email", r['email_id_fathers'], color: const Color(0xFFF59E0B)),
          _row(Icons.woman_outlined, "Mother's Name", r['mothers_name'], color: const Color(0xFFF59E0B)),
          _row(Icons.work_outline, "Mother's Occupation", r['mothers_occupation'], color: const Color(0xFFF59E0B)),
          _row(Icons.phone_outlined, "Mother's Mobile", r['mother_mobile_no'], color: const Color(0xFFF59E0B)),
          _row(Icons.email_outlined, "Mother's Email", r['email_id_mothers'], color: const Color(0xFFF59E0B)),
          _row(Icons.currency_rupee_outlined, 'Annual Income', r['gross_annual_income'], color: const Color(0xFFF59E0B)),
        ],
      ),
      _infoSectionCard(
        title: 'Local Guardian',
        icon: Icons.shield_outlined,
        accentColor: const Color(0xFF8B5CF6),
        rows: [
          _row(Icons.person_outline, 'Name', r['guardian_full_name'], color: const Color(0xFF8B5CF6)),
          _row(Icons.diversity_1_outlined, 'Relationship', r['guardian_relationship_with_student'], color: const Color(0xFF8B5CF6)),
          _row(Icons.phone_outlined, 'Mobile', r['guardian_mobile_no'], color: const Color(0xFF8B5CF6)),
          _row(Icons.email_outlined, 'Email', r['guardian_email_id'], color: const Color(0xFF8B5CF6)),
          _row(Icons.business_outlined, 'Company', r['guardian_working_comapany'], color: const Color(0xFF8B5CF6)),
          _row(Icons.home_outlined, 'Address', r['guardian_address'], color: const Color(0xFF8B5CF6)),
          _row(Icons.location_city_outlined, 'City', r['guardian_city'], color: const Color(0xFF8B5CF6)),
          _row(Icons.flag_outlined, 'State', r['guardian_state'], color: const Color(0xFF8B5CF6)),
        ],
      ),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [_responsiveSections(isWide, sections)],
    );
  }

  Widget _buildAcademicsTab(Map<String, dynamic> r, bool isWide) {
    final isArticled = _val(r['x_aarticleship_registration']).toLowerCase() == 'yes';
    final lowerSections = <Widget>[
      if (isArticled)
        _infoSectionCard(
          title: 'Articleship Details',
          icon: Icons.work_history_outlined,
          accentColor: const Color(0xFF6366F1),
          rows: [
            _row(Icons.numbers_outlined, 'Registration No.', r['articlship_registration_no'], color: const Color(0xFF6366F1)),
            _row(Icons.apartment_outlined, 'Firm Name', r['firm_name'], color: const Color(0xFF6366F1)),
            _row(Icons.numbers_outlined, 'CA Firm Reg. No.', r['ca_firm_registration_no'], color: const Color(0xFF6366F1)),
            _row(Icons.home_work_outlined, 'CA Firm Address', r['ca_firm_address'], color: const Color(0xFF6366F1)),
            _row(Icons.person_outline, 'Principal CA', r['name_of_principal_chartered_account'], color: const Color(0xFF6366F1)),
            _row(Icons.phone_outlined, 'Principal CA Mobile', r['principal_ca_mobile_no'], color: const Color(0xFF6366F1)),
            _row(Icons.email_outlined, 'Principal CA Email', r['principal_ca_email_id'], color: const Color(0xFF6366F1)),
            _row(Icons.date_range_outlined, 'Working From', r['working_with_current_ca_from_date'], color: const Color(0xFF6366F1)),
            _row(Icons.date_range_outlined, 'Working To', r['working_with_current_ca_to_date'], color: const Color(0xFF6366F1)),
            _row(Icons.school_outlined, 'Articleship Period From', r['educational_year_from_date'], color: const Color(0xFF6366F1)),
            _row(Icons.school_outlined, 'Articleship Period To', r['educational_year_to_date'], color: const Color(0xFF6366F1)),
          ],
        ),
      _infoSectionCard(
        title: 'CA Final Exam',
        icon: Icons.event_note_outlined,
        accentColor: const Color(0xFFFB923C),
        rows: [
          _row(Icons.looks_one_outlined, 'Group 1 Month', r['ca_final_group_one_month'], color: const Color(0xFFFB923C)),
          _row(Icons.looks_one_outlined, 'Group 1 Year', r['ca_final_group_one_year'], color: const Color(0xFFFB923C)),
          _row(Icons.looks_two_outlined, 'Group 2 Month', r['ca_final_group_two_month'], color: const Color(0xFFFB923C)),
          _row(Icons.looks_two_outlined, 'Group 2 Year', r['ca_final_group_two_year'], color: const Color(0xFFFB923C)),
        ],
      ),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildAcademicSnapshot(r),
        const SizedBox(height: 4),
        _responsiveSections(isWide, lowerSections),
      ],
    );
  }

  Widget _buildRecommendationTab(Map<String, dynamic> r) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _infoSectionCard(
          title: 'Recommendation',
          icon: Icons.recommend_outlined,
          accentColor: const Color(0xFF10B981),
          rows: [
            _row(Icons.diversity_3_outlined, 'Recommended By', _recommendation(r), color: const Color(0xFF10B981)),
            _row(Icons.home_outlined, 'Introducer Address', r['introducer_address'], color: const Color(0xFF10B981)),
            _row(Icons.phone_outlined, 'Introducer Mobile', r['introducer_mobile_no'], color: const Color(0xFF10B981)),
            _row(Icons.email_outlined, 'Introducer Email', r['introducer_email_id'], color: const Color(0xFF10B981)),
          ],
        ),
      ],
    );
  }

  Widget _buildQuestionnaireTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: 'Admission Questionnaire',
          icon: Icons.quiz_outlined,
          accentColor: const Color(0xFFF43F5E),
          children: [
            for (final q in _questions) ...[
              Text(q.value,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: _questionControllers[q.key],
                maxLines: null,
                minLines: 1,
                decoration: const InputDecoration(isDense: true),
              ),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ],
    );
  }

  /// Places two widgets side by side on wide screens (so a form fits
  /// without scrolling) and stacks them on narrow ones, where scrolling
  /// a form is normal and expected.
  Widget _twoCol(bool isWide, Widget left, Widget right) {
    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [left, const SizedBox(height: 14), right],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 16),
        Expanded(child: right),
      ],
    );
  }

  /// "Assigned To" (`assigned_to`, a res.users relation) — pre-filled
  /// with the logged-in interviewer even before the record has ever
  /// been saved, since that's exactly what gets written the moment
  /// marks are entered (mirrors Odoo's own onchange behaviour). Once the
  /// record actually has a saved value, that value is shown instead.
  Widget _buildAssignedToRow(Map<String, dynamic> r) {
    final assignedName = _has(r['assigned_to']) ? _val(r['assigned_to']) : _loggedInUserName;
    if (assignedName.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: _brandPurple.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _brandPurple.withOpacity(0.25)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: _brandPurple,
            child: Text(assignedName[0].toUpperCase(),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Assigned To',
                    style: TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                const SizedBox(height: 2),
                Text(assignedName,
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              ],
            ),
          ),
          Icon(Icons.verified_user_outlined, size: 18, color: _brandPurple.withOpacity(0.6)),
        ],
      ),
    );
  }

  Widget _buildAssessmentTab(Map<String, dynamic> r, bool isWide) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: 'Interviewer Assessment',
          icon: Icons.fact_check_outlined,
          accentColor: const Color(0xFF7C3AED),
          children: [
            _buildAssignedToRow(r),
            _twoCol(
              isWide,
              _labeledDropdown('Basic Eligibility', _basicEligibility, _eligibilityOptions,
                  (v) => setState(() => _basicEligibility = v),
                  isLast: true, required: true),
              _labeledDropdown('Local Guardian', _localGuardian, _eligibilityOptions,
                  (v) => setState(() => _localGuardian = v),
                  isLast: true, required: true),
            ),
            const SizedBox(height: 14),
            _twoCol(
              isWide,
              _labeledDropdown('Introducer/Recommendation', _introducerRecommendation,
                  _eligibilityOptions, (v) => setState(() => _introducerRecommendation = v),
                  isLast: true, required: true),
              _labeledDropdown('Overall Assessment', _overallAssessment, _assessmentOptions,
                  (v) => setState(() => _overallAssessment = v),
                  isLast: true, required: true),
            ),
            const SizedBox(height: 14),
            _labeledField('Interviewer Comments', _commentsController, maxLines: 4, isLast: true),
          ],
        ),
        _sectionCard(
          title: 'Interview Marks',
          icon: Icons.grade_outlined,
          accentColor: _brandPurple,
          children: [
            _twoCol(
              isWide,
              _row(Icons.speed_outlined, 'Marks Range',
                      _val(r['interviewer_mark_range']).isEmpty
                          ? '0-100'
                          : _val(r['interviewer_mark_range']),
                      color: _brandPurple) ??
                  const SizedBox.shrink(),
              _labeledField('Interview Obtain Marks', _marksController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  isLast: true,
                  required: true),
            ),
            const SizedBox(height: 14),
            // CGPA is the interviewer's own weighted score — it's kept
            // hidden until the interview has actually been submitted
            // (state moves to "Approved By Interviewer"), rather than
            // shown as a running/unofficial number beforehand.
            if (_state == 'Approved By Interviewer')
              _twoCol(
                isWide,
                _row(Icons.percent_outlined, 'Academic %', '${_decimal2(r['ipcc_average'])}%',
                        color: _brandPurple) ??
                    const SizedBox.shrink(),
                _row(Icons.emoji_events_outlined, 'CGPA', _decimal2(_cgpaDisplay ?? r['cgpa']),
                        color: _brandPurple) ??
                    const SizedBox.shrink(),
              )
            else
              _row(Icons.percent_outlined, 'Academic %', '${_decimal2(r['ipcc_average'])}%',
                      color: _brandPurple) ??
                  const SizedBox.shrink(),
          ],
        ),
      ],
    );
  }

  /// A composite 0-100 score computed from the data already on this
  /// screen — academic average, rank-holder status, single-attempt
  /// pass, and how many of the 9 questionnaire answers are substantive
  /// (>=10 characters). This is a transparent, rule-based heuristic, not
  /// a machine-learning assessment of the *content* of the candidate's
  /// answers (this app has no NLP/LLM wired in) — labelled and explained
  /// as such in the tab itself so it isn't mistaken for more than it is.
  ({
    double score,
    double academicAvg,
    bool isRankHolder,
    bool passedSingle,
    int answered,
    int total,
    double completeness,
  }) _computeAiProfile(Map<String, dynamic> r) {
    final academicAvg = (double.tryParse(_val(r['ipcc_average'])) ?? 0.0).clamp(0.0, 100.0);
    final isRankHolder = _has(r['ipc_inter_rank']);
    final passedSingle = _val(r['passed_single_attempt']).toLowerCase() == 'yes';

    var answered = 0;
    for (final q in _questions) {
      if (_val(r[q.key]).trim().length >= 10) answered++;
    }
    final total = _questions.length;
    final completeness = total == 0 ? 0.0 : (answered / total) * 100;

    final score = (academicAvg * 0.40) +
        ((isRankHolder ? 100 : 0) * 0.15) +
        ((passedSingle ? 100 : 0) * 0.15) +
        (completeness * 0.30);

    return (
      score: score,
      academicAvg: academicAvg,
      isRankHolder: isRankHolder,
      passedSingle: passedSingle,
      answered: answered,
      total: total,
      completeness: completeness,
    );
  }

  Widget _aiFactorBar(String label, IconData icon, double percent, Color color, String detail) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(9)),
                child: Icon(icon, size: 15, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              ),
              Text(detail,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: (percent / 100).clamp(0.0, 1.0),
              minHeight: 10,
              backgroundColor: color.withOpacity(0.14),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiProfileTab(Map<String, dynamic> r) {
    final profile = _computeAiProfile(r);
    final score = profile.score;
    final String label;
    final Color color;
    if (score >= 75) {
      label = 'Strong Candidate';
      color = AppColors.success;
    } else if (score >= 55) {
      label = 'Promising';
      color = const Color(0xFFF59E0B);
    } else {
      label = 'Needs Review';
      color = AppColors.danger;
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: 'AI Profile Ranking',
          icon: Icons.auto_awesome_outlined,
          accentColor: _brandPurple,
          children: [
            Center(
              child: SizedBox(
                width: 160,
                height: 160,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 160,
                      height: 160,
                      child: CircularProgressIndicator(
                        value: (score / 100).clamp(0.0, 1.0),
                        strokeWidth: 14,
                        backgroundColor: color.withOpacity(0.14),
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(score.toStringAsFixed(2),
                            style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: color)),
                        Text('out of 100',
                            style: const TextStyle(
                                fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
                child: Text(label,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: color)),
              ),
            ),
            const SizedBox(height: 20),
            _aiFactorBar('Academic Performance (40%)', Icons.school_outlined, profile.academicAvg,
                const Color(0xFF3B82F6), '${profile.academicAvg.toStringAsFixed(2)}%'),
            _aiFactorBar('IPC/Inter Rank Holder (15%)', Icons.emoji_events_outlined,
                profile.isRankHolder ? 100 : 0, const Color(0xFFF59E0B), profile.isRankHolder ? 'Yes' : 'No'),
            _aiFactorBar('Passed in Single Attempt (15%)', Icons.check_circle_outline,
                profile.passedSingle ? 100 : 0, AppColors.success, profile.passedSingle ? 'Yes' : 'No'),
            _aiFactorBar(
                'Questionnaire Engagement (30%)',
                Icons.quiz_outlined,
                profile.completeness,
                _brandPurple,
                '${profile.answered}/${profile.total} answered'),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 16, color: AppColors.textSecondary),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This is a computed composite score from academic results, rank status, single-attempt pass, and how many questionnaire answers are filled in — not a machine reading of the answers\' content.',
                      style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // The whole Scaffold (body AND the Save/Submit bar) is built inside
    // this FutureBuilder rather than just the body — bottomNavigationBar
    // lives outside whatever subtree FutureBuilder itself rebuilds, so if
    // it were built separately it would never pick up the loaded record
    // (or _saving toggles) and the buttons would just never appear.
    return FutureBuilder<Map<String, dynamic>>(
      future: _recordFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(title: const Text('Interview Sheet')),
            body: const AppScreenBackground(child: LoadingView()),
          );
        } else if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Interview Sheet')),
            body: AppScreenBackground(
                child: ErrorView(message: 'Error: ${snapshot.error}')),
          );
        }

        final r = snapshot.data!;
        final isWide = MediaQuery.sizeOf(context).width > 900;

        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 60,
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('RVG Educational Foundation',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white70)),
                SizedBox(height: 2),
                Text('Interview Sheet',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
              ],
            ),
            backgroundColor: _brandPurple,
            foregroundColor: Colors.white,
            flexibleSpace: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [_brandPurple, _brandPurpleDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(
                  child: FutureBuilder<Map<String, dynamic>?>(
                    future: _userDetailsFuture,
                    builder: (context, snapshot) {
                      final name = (snapshot.data?['name'] as String?) ?? '';
                      if (name.isEmpty) return const SizedBox.shrink();
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.person_outline, size: 15, color: Colors.white),
                            const SizedBox(width: 6),
                            Text(name,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
          body: AppScreenBackground(
            child: Column(
                children: [
                  _buildHeader(r),
                  const SizedBox(height: 12),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                            color: _brandPurple.withOpacity(0.10),
                            blurRadius: 10,
                            offset: const Offset(0, 4)),
                      ],
                    ),
                    child: TabBar(
                      controller: _tabController,
                      isScrollable: true,
                      labelColor: _brandPurpleDark,
                      unselectedLabelColor: AppColors.textSecondary,
                      indicatorColor: _brandPurple,
                      indicatorWeight: 3,
                      labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      unselectedLabelStyle:
                          const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      tabs: [
                        const Tab(
                            icon: Icon(Icons.badge_outlined, size: 20, color: _brandPurple), text: 'Profile'),
                        const Tab(
                            icon: Icon(Icons.family_restroom_outlined, size: 20, color: Color(0xFFF59E0B)),
                            text: 'Family'),
                        const Tab(
                            icon: Icon(Icons.school_outlined, size: 20, color: Color(0xFF6366F1)),
                            text: 'Academics'),
                        const Tab(
                            icon: Icon(Icons.recommend_outlined, size: 20, color: Color(0xFF10B981)),
                            text: 'Recommendation'),
                        const Tab(
                            icon: Icon(Icons.quiz_outlined, size: 20, color: Color(0xFFF43F5E)),
                            text: 'Questionnaire'),
                        const Tab(
                            icon: Icon(Icons.fact_check_outlined, size: 20, color: Color(0xFF7C3AED)),
                            text: 'Assessment & Marks'),
                        Tab(
                          icon: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              const Icon(Icons.auto_awesome, size: 20, color: AppColors.accentGold),
                              Positioned(
                                top: -4,
                                right: -10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: AppColors.danger,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text('NEW',
                                      style: TextStyle(
                                          fontSize: 7.5, fontWeight: FontWeight.w800, color: Colors.white)),
                                ),
                              ),
                            ],
                          ),
                          text: 'AI Profile Ranking',
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildProfileTab(r, isWide),
                        _buildFamilyTab(r, isWide),
                        _buildAcademicsTab(r, isWide),
                        _buildRecommendationTab(r),
                        _buildQuestionnaireTab(),
                        _buildAssessmentTab(r, isWide),
                        _buildAiProfileTab(r),
                      ],
                    ),
                  ),
                ],
              ),
          ),
          bottomNavigationBar: _state == 'Validated By Admin' && _tabController.index == _assessmentTabIndex
              ? SafeArea(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 12,
                            offset: const Offset(0, -4)),
                      ],
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _saving ? null : _finalSubmit,
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                        child: _saving
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('Final Submit'),
                      ),
                    ),
                  ),
                )
              : null,
        );
      },
    );
  }
}

/// A rainbow-sparkle success celebration shown after a successful Final
/// Submit — the Flutter equivalent of Odoo's own "rainbow man" widget
/// effect on `action_interview_approve`. Auto-dismisses itself after
/// its animation finishes.
class _CelebrationDialog extends StatefulWidget {
  const _CelebrationDialog();

  @override
  State<_CelebrationDialog> createState() => _CelebrationDialogState();
}

class _CelebrationDialogState extends State<_CelebrationDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const List<Color> _rainbow = [
    Color(0xFFEF4444),
    Color(0xFFF59E0B),
    Color(0xFFFACC15),
    Color(0xFF22C55E),
    Color(0xFF3B82F6),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))
      ..addListener(() => setState(() {}))
      ..forward();
    Future.delayed(const Duration(milliseconds: 1900), () {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _sparkle(int i) {
    const count = 8;
    final angle = (i / count) * 2 * math.pi;
    final delayStart = 0.08 * (i % 4);
    final t = ((_controller.value - delayStart) / (1 - delayStart)).clamp(0.0, 1.0);
    final opacity = (t < 0.5 ? t * 2 : (1 - t) * 2).clamp(0.0, 1.0);
    final radius = 58 + 22 * t;
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(math.cos(angle) * radius, math.sin(angle) * radius),
        child: Icon(Icons.auto_awesome, size: 16, color: _rainbow[i % _rainbow.length]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _controller.value.clamp(0.0, 1.0);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 30, offset: Offset(0, 14))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 160,
              height: 160,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform.rotate(
                    angle: t * 2 * math.pi,
                    child: Container(
                      width: 130,
                      height: 130,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: SweepGradient(colors: _rainbow),
                      ),
                    ),
                  ),
                  Container(
                    width: 102,
                    height: 102,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                  ),
                  Transform.scale(
                    scale: Curves.elasticOut.transform(t),
                    child: const Icon(Icons.check_circle, color: AppColors.success, size: 72),
                  ),
                  for (var i = 0; i < 8; i++) _sparkle(i),
                ],
              ),
            ),
            const SizedBox(height: 22),
            const Text('Interview Submitted!',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            const Text('Your interview has been successfully submitted.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
