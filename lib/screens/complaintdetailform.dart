import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:untitled/services/app_config.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class ComplaintDetailForm extends StatefulWidget {
  final OdooClient client;
  final int complaintId;
  final int? sessionStudentId; // Pass session student ID

  const ComplaintDetailForm({
    Key? key,
    required this.client,
    required this.complaintId,
    this.sessionStudentId,
  }) : super(key: key);

  @override
  _ComplaintDetailFormState createState() => _ComplaintDetailFormState();
}

class _ComplaintDetailFormState extends State<ComplaintDetailForm> {
  late Future<Map<String, dynamic>> _complaintDetails;
  String _assigneeDetails = '';
  String? _sessionId;
  bool _isHostelAdmin = false;

  @override
  void initState() {
    super.initState();
    _complaintDetails = fetchComplaintDetails(widget.complaintId);
    _loadSessionId();
    _checkHostelAdmin();
  }

  /// Needed to authenticate the inline attachment image request — Odoo's
  /// `/web/image` endpoint requires the session cookie the same way the
  /// invoice/report downloads elsewhere in the app do.
  Future<void> _loadSessionId() async {
    final prefs = await SharedPreferences.getInstance();
    final sessionString = prefs.getString('odoo_session');
    if (sessionString != null) {
      final session = OdooSession.fromJson(jsonDecode(sessionString));
      if (mounted) setState(() => _sessionId = session.id);
    }
  }

  /// Assign / Close / Reopen are admin-only actions — gated on the
  /// logged-in user's own `student.student.is_hostel_rector` flag rather
  /// than the unused `sessionStudentId` parameter, which every caller of
  /// this screen currently leaves null (so it was never actually hiding
  /// these buttons from students).
  Future<void> _checkHostelAdmin() async {
    try {
      final userId = widget.client.sessionId?.userId;
      if (userId == null) return;

      final userRows = await widget.client.callKw({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [userId]
        ],
        'kwargs': {
          'fields': ['login', 'email']
        },
      });
      if (userRows.isEmpty) return;
      final login = (userRows[0]['login'] ?? '').toString();
      final email = (userRows[0]['email'] ?? '').toString();
      final matchEmail = login.isNotEmpty ? login : email;
      if (matchEmail.isEmpty) return;

      final studentRows = await widget.client.callKw({
        'model': 'student.student',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['student_application_email_id', '=ilike', matchEmail]
          ],
          'fields': ['is_hostel_rector'],
          'limit': 1,
        },
      });
      if (studentRows.isEmpty) return;
      final isRector = studentRows[0]['is_hostel_rector'] == true;
      if (mounted) setState(() => _isHostelAdmin = isRector);
    } catch (e) {
      print('Error checking hostel admin status: $e');
    }
  }

  Future<Map<String, dynamic>> fetchComplaintDetails(int complaintId) async {
    try {
      final response = await widget.client.callKw({
        'model': 'student.complaint',
        'method': 'read',
        'args': [
          [complaintId]
        ],
        'kwargs': {
          'fields': [
            'hostel_user',
            'student_code',
            'hostel',
            'room',
            'complaint_title',
            'complaint_date',
            'complaint_type',
            'x_sub_categoary',
            'description',
            'material_used',
            'reference_no',
            'x_feedback',
            'x_food_quality',
            'assignee_details',
            'state',
          ],
        },
      });

      if (response.isNotEmpty) {
        final complaint = response[0] as Map<String, dynamic>;

        // Looked up directly instead of reading the `attachement` binary
        // field (which dragged the whole base64 image into this response
        // and returns `false` when empty, so a `!= null` check was always
        // true). Matches either the field-backed attachment or a plain
        // one attached to the record.
        final attachmentResponse = await widget.client.callKw({
          'model': 'ir.attachment',
          'method': 'search_read',
          'args': [],
          'kwargs': {
            'domain': [
              ['res_model', '=', 'student.complaint'],
              ['res_id', '=', complaintId],
              '|',
              ['res_field', '=', 'attachement'],
              ['res_field', '=', false],
            ],
            'fields': ['id'],
            'order': 'id desc',
            'limit': 1,
          },
        });

        if (attachmentResponse.isNotEmpty) {
          complaint['attachment_id'] = attachmentResponse[0]['id'];
        }

        return complaint;
      } else {
        throw Exception('Complaint not found');
      }
    } catch (e) {
      print('Error fetching complaint details: $e');
      throw e;
    }
  }

  Future<void> _assignComplaint(int complaintId, String assigneeDetails) async {
    try {
      // Update the assignee details
      final writeResponse = await widget.client.callKw({
        'model': 'student.complaint',
        'method': 'write',
        'args': [
          [complaintId],
          {
            'assignee_details': assigneeDetails,
          },
        ],
        'kwargs': {},
      });

      if (writeResponse != true) {
        throw Exception('Failed to update assignee details');
      }

      // Call the action_assigned_app method on the same record
      final response = await widget.client.callKw({
        'model': 'student.complaint',
        'method': 'action_assigned_app',
        'args': [
          [complaintId] // This makes "self" = that record in Odoo
        ],
        'kwargs': {},
      });

      print(response);
      if (response == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Complaint assigned successfully')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to assign complaint')),
        );
      }
    } catch (e) {
      print('Error assigning complaint: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  Future<void> _closeComplaint(int complaintId) async {
    try {
      final response = await widget.client.callKw({
        'model': 'student.complaint',
        'method': 'close_complaint',
        'args': [
          [complaintId] // Pass as list of IDs
        ],
        'kwargs': {},
      });

      // Log full response in console
      print('✅ Close complaint response: $response (${response.runtimeType})');

      if (response == true || response == 'true') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Complaint closed successfully')),
        );
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to close complaint. Response: $response')),
        );
      }
    } catch (e) {
      print('❌ Error closing complaint: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }


  Future<void> _reopenComplaint(int complaintId) async {
    try {
      final response = await widget.client.callKw({
        'model': 'student.complaint',
        'method': 'not_close_complaint',
        'args': [
          [complaintId] // Pass the record ID here
        ],
        'kwargs': {},
      });

      if (response == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Complaint reopened successfully')),
        );
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Done')),
        );
      }
    } catch (e) {
      print('Error reopening complaint: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }


  /// Student name together with their code/id, e.g. "Rahul Shah (M-10736)".
  String _studentLabel(Map<String, dynamic> complaint) {
    final name = odooText(complaint['hostel_user']);
    final code = odooText(complaint['student_code']);
    if (name.isEmpty) return code;
    return code.isEmpty ? name : '$name ($code)';
  }

  List<Widget> _detailRows(List<(String, String)> rows) => [
        for (final r in rows)
          if (r.$2.isNotEmpty) DetailRow(label: r.$1, value: r.$2),
      ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Complaint Details'),
      ),
      body: AppScreenBackground(
        child: FutureBuilder<Map<String, dynamic>>(
          future: _complaintDetails,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            } else if (!snapshot.hasData) {
              return const EmptyState(message: 'Complaint details not available');
            } else {
              final complaint = snapshot.data!;
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppCard(
                      margin: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            odooText(complaint['complaint_title']),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Complaint #${complaint['id']}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Divider(),
                          // Odoo returns many2one fields as [id, name] and
                          // empty ones as `false` — shown raw that printed
                          // "[12, Name]" / "false". Names are extracted and
                          // blank rows are hidden instead.
                          ..._detailRows([
                            ('Student', _studentLabel(complaint)),
                            ('Student Code', odooText(complaint['student_code'])),
                            ('Hostel', odooText(complaint['hostel'])),
                            ('Room', odooText(complaint['room'])),
                            ('Complaint Date', odooText(complaint['complaint_date'])),
                            ('Complaint Type', odooText(complaint['complaint_type'])),
                            ('Sub Category', odooText(complaint['x_sub_categoary'])),
                            ('Description', odooText(complaint['description'])),
                            ('Material Used', odooText(complaint['material_used'])),
                            ('Reference No.', odooText(complaint['reference_no'])),
                            ('Feedback', odooText(complaint['x_feedback'])),
                            ('Food Quality', odooText(complaint['x_food_quality'])),
                            ('Assignee Details', odooText(complaint['assignee_details'])),
                          ]),
                        ],
                      ),
                    ),
                    if (complaint['attachment_id'] != null) ...[
                      const SizedBox(height: 20),
                      const Text('Attachment',
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: _sessionId == null
                            ? const SizedBox(
                                height: 220,
                                child: Center(child: CircularProgressIndicator()))
                            : Image.network(
                                '${AppConfig.baseUrl}/web/image/${complaint['attachment_id']}',
                                headers: {'Cookie': 'session_id=$_sessionId'},
                                height: 220,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                loadingBuilder: (context, child, progress) => progress == null
                                    ? child
                                    : const SizedBox(
                                        height: 220,
                                        child: Center(child: CircularProgressIndicator())),
                                errorBuilder: (context, error, stack) => Container(
                                  height: 220,
                                  alignment: Alignment.center,
                                  color: AppColors.surfaceMuted,
                                  child: const Text('Could not load attachment',
                                      style: TextStyle(color: AppColors.textSecondary)),
                                ),
                              ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (_isHostelAdmin) ...[
                      OutlinedButton.icon(
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (context) => AlertDialog(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                              title: const Text('Assignee Details',
                                  style: TextStyle(fontWeight: FontWeight.w800)),
                              content: TextFormField(
                                decoration: InputDecoration(
                                  labelText: 'Assignee Details',
                                ),
                                onChanged: (value) {
                                  _assigneeDetails = value;
                                },
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                  },
                                  child: Text('Close'),
                                ),
                                ElevatedButton(
                                  onPressed: () {
                                    // Make RPC call to assign complaint
                                    _assignComplaint(complaint['id'], _assigneeDetails);
                                    Navigator.of(context).pop();
                                  },
                                  child: Text('Assign'),
                                ),
                              ],
                            ),
                          );
                        },
                        icon: const Icon(Icons.person_add_alt_outlined, size: 18),
                        label: Text('Assign'),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: () {
                          // Make RPC call to close the complaint
                          _closeComplaint(complaint['id']);
                        },
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: Text('Close Complaint'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: () {
                          // Make RPC call to reopen the complaint
                          _reopenComplaint(complaint['id']);
                        },
                        icon: const Icon(Icons.replay_outlined, size: 18),
                        label: Text('Reopen Complaint'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.warning,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }
          },
        ),
      ),
    );
  }
}
