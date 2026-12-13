import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// "My Profile" — a read-only view of the student's own admission
/// application (student.application, Odoo 13), showing the fields that
/// matter to the student themselves: identity, contact, admission,
/// parent, guardian and (when applicable) articleship details.
///
/// Students create their own application form, so the record's standard
/// Odoo "Created by" field (`create_uid`) is the logged-in student's user
/// id — the record is resolved via
/// `[('create_uid', '=', <logged in user id>)]`.
class ProfileScreen extends StatefulWidget {
  final OdooClient client;

  const ProfileScreen({Key? key, required this.client}) : super(key: key);

  @override
  _ProfileScreenState createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late Future<Map<String, dynamic>?> _applicationFuture;

  static const _fields = [
    'state',
    'form_no',
    'application_type',
    'student_image',
    'username',
    'email',
    'name',
    'middle_name',
    'last_name',
    'date_of_birth',
    'age',
    'gender',
    'blood_group',
    'x_native_place',
    'hostel_name',
    'current_term',
    'hostel_seat_type',
    'correspondance_address',
    'personal_city',
    'personal_district',
    'personal_state_name',
    'personal_pincode',
    'mobile_no',
    'pan_card_no',
    'aadhar_card_no',
    'fathers_name',
    'fathers_occupation',
    'father_mobile_no',
    'email_id_fathers',
    'mothers_name',
    'mothers_occupation',
    'mother_mobile_no',
    'email_id_mothers',
    'gross_annual_income',
    'guardian_full_name',
    'guardian_relationship_with_student',
    'guardian_mobile_no',
    'guardian_email_id',
    'guardian_working_comapany',
    'guardian_address',
    'guardian_city',
    'guardian_state',
    'x_aarticleship_registration',
    'articlship_registration_no',
    'firm_name',
    'ca_firm_registration_no',
    'ca_firm_address',
    'name_of_principal_chartered_account',
    'principal_ca_mobile_no',
    'principal_ca_email_id',
  ];

  @override
  void initState() {
    super.initState();
    _applicationFuture = _fetchApplication();
  }

  Future<Map<String, dynamic>?> _fetchApplication() async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return null;

    final response = await widget.client.callKw({
      'model': 'student.application',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['create_uid', '=', userId],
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

  ImageProvider? _decodeImage(dynamic raw) {
    if (raw == null || raw == false) return null;
    try {
      return MemoryImage(base64Decode(raw.toString()));
    } catch (_) {
      return null;
    }
  }

  String _fullName(Map<String, dynamic> a) {
    final parts = [_val(a['name']), _val(a['middle_name']), _val(a['last_name'])]
        .where((p) => p.isNotEmpty);
    return parts.isEmpty ? _val(a['username']) : parts.join(' ');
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
      ),
      body: AppScreenBackground(
        child: FutureBuilder<Map<String, dynamic>?>(
          future: _applicationFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView(label: 'Loading your profile...');
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            } else if (snapshot.data == null) {
              return const EmptyState(
                message: 'No application record found for your account',
                icon: Icons.person_outline,
              );
            }

            final a = snapshot.data!;
            final isArticled = (a['x_aarticleship_registration'] ?? '')
                .toString()
                .toLowerCase() ==
                'yes';

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Photo + name + status header.
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: AppColors.headerGradient,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.25),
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
                          backgroundImage: _decodeImage(a['student_image']),
                          child: _decodeImage(a['student_image']) == null
                              ? const Icon(Icons.person, size: 44, color: AppColors.primary)
                              : null,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _fullName(a).isEmpty ? 'Student' : _fullName(a),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (_has(a['email'])) ...[
                          const SizedBox(height: 4),
                          Text(
                            _val(a['email']),
                            style: const TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ],
                        if (_has(a['state'])) ...[
                          const SizedBox(height: 10),
                          StatusPill(label: _val(a['state'])),
                        ],
                        if (_has(a['form_no'])) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Application No: ${_val(a['form_no'])}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  _section('Personal Details', Icons.badge_outlined, _clean([
                    _row(Icons.cake_outlined, 'Date of Birth', a['date_of_birth']),
                    _row(Icons.numbers_outlined, 'Age', a['age']),
                    _row(Icons.wc_outlined, 'Gender', a['gender']),
                    _row(Icons.bloodtype_outlined, 'Blood Group', a['blood_group']),
                    _row(Icons.place_outlined, 'Native Place', a['x_native_place']),
                  ])),

                  _section('Admission Details', Icons.school_outlined, _clean([
                    _row(Icons.assignment_ind_outlined, 'Application Type', a['application_type']),
                    _row(Icons.apartment_outlined, 'Hostel', a['hostel_name']),
                    _row(Icons.date_range_outlined, 'Admission Term', a['current_term']),
                    _row(Icons.king_bed_outlined, 'Seat Type', a['hostel_seat_type']),
                  ])),

                  _section('Contact Details', Icons.contact_phone_outlined, _clean([
                    _row(Icons.home_outlined, 'Address', a['correspondance_address']),
                    _row(Icons.location_city_outlined, 'City', a['personal_city']),
                    _row(Icons.map_outlined, 'District', a['personal_district']),
                    _row(Icons.flag_outlined, 'State', a['personal_state_name']),
                    _row(Icons.markunread_mailbox_outlined, 'Pincode', a['personal_pincode']),
                    _row(Icons.phone_outlined, 'Mobile', a['mobile_no']),
                    _row(Icons.credit_card_outlined, 'PAN Card', a['pan_card_no']),
                    _row(Icons.badge_outlined, 'Aadhar Card', a['aadhar_card_no']),
                  ])),

                  _section('Parent Details', Icons.family_restroom_outlined, _clean([
                    _row(Icons.man_outlined, "Father's Name", a['fathers_name']),
                    _row(Icons.work_outline, "Father's Occupation", a['fathers_occupation']),
                    _row(Icons.phone_outlined, "Father's Mobile", a['father_mobile_no']),
                    _row(Icons.email_outlined, "Father's Email", a['email_id_fathers']),
                    _row(Icons.woman_outlined, "Mother's Name", a['mothers_name']),
                    _row(Icons.work_outline, "Mother's Occupation", a['mothers_occupation']),
                    _row(Icons.phone_outlined, "Mother's Mobile", a['mother_mobile_no']),
                    _row(Icons.email_outlined, "Mother's Email", a['email_id_mothers']),
                    _row(Icons.currency_rupee_outlined, 'Annual Income', a['gross_annual_income']),
                  ])),

                  _section('Local Guardian', Icons.shield_outlined, _clean([
                    _row(Icons.person_outline, 'Name', a['guardian_full_name']),
                    _row(Icons.diversity_1_outlined, 'Relationship', a['guardian_relationship_with_student']),
                    _row(Icons.phone_outlined, 'Mobile', a['guardian_mobile_no']),
                    _row(Icons.email_outlined, 'Email', a['guardian_email_id']),
                    _row(Icons.business_outlined, 'Company', a['guardian_working_comapany']),
                    _row(Icons.home_outlined, 'Address', a['guardian_address']),
                    _row(Icons.location_city_outlined, 'City', a['guardian_city']),
                    _row(Icons.flag_outlined, 'State', a['guardian_state']),
                  ])),

                  if (isArticled)
                    _section('Articleship Details', Icons.work_history_outlined, _clean([
                      _row(Icons.numbers_outlined, 'Registration No.', a['articlship_registration_no']),
                      _row(Icons.apartment_outlined, 'Firm Name', a['firm_name']),
                      _row(Icons.numbers_outlined, 'CA Firm Reg. No.', a['ca_firm_registration_no']),
                      _row(Icons.home_work_outlined, 'CA Firm Address', a['ca_firm_address']),
                      _row(Icons.person_outline, 'Principal CA', a['name_of_principal_chartered_account']),
                      _row(Icons.phone_outlined, "Principal CA Mobile", a['principal_ca_mobile_no']),
                      _row(Icons.email_outlined, "Principal CA Email", a['principal_ca_email_id']),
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
