import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:untitled/screens/AddComplaint.dart';
import 'package:untitled/screens/complaintdetailform.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/services/role_helper.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Complaint List — organized with a status filter row ("All" + each
/// distinct status actually present in your complaints) above the list.
/// A filter row is used instead of a fixed TabBar because the exact set of
/// complaint statuses isn't known in advance — it's whatever your Odoo
/// instance's student.complaint.state values turn out to be.
class ComplaintList extends StatefulWidget {
  final OdooClient client;

  const ComplaintList({Key? key, required this.client}) : super(key: key);

  @override
  _ComplaintListState createState() => _ComplaintListState();
}

class _ComplaintListState extends State<ComplaintList> {
  late Future<List<dynamic>> _complaintRecords;
  String? _selectedState; // null = "All"

  @override
  void initState() {
    super.initState();
    _complaintRecords = fetchComplaintRecords();
  }

  void _refresh() {
    setState(() => _complaintRecords = fetchComplaintRecords());
  }

  Future<List<dynamic>> fetchComplaintRecords() async {
    try {
      // Was filtering on `create_uid = <logged-in user>`, but a brand
      // new complaint not showing up after refresh points at that not
      // reliably matching (custom Odoo create logic can run under a
      // different effective user). Filtering on `hostel_user` — the
      // student's own `hostel.student` record, resolved the same
      // confirmed-working way as the Leave/Complaint forms — is also
      // the semantically correct "my complaints" filter regardless.
      final studentID = await SessionHelper.getStudentId();
      // No-match-at-all domain by default so an unresolved student never
      // falls through to showing every student's complaints.
      List<dynamic> domain = [
        ['id', '=', 0]
      ];
      // Hostel admins (rectors) work the whole queue — they see every
      // student's complaints, not just their own.
      if (await RoleHelper.isHostelRector(widget.client)) {
        domain = [];
      } else if (studentID != null) {
        final hostelStudentResponse = await widget.client.callKw({
          'model': 'hostel.student',
          'method': 'search_read',
          'args': [],
          'kwargs': {
            'domain': [
              ['student_id', '=', studentID]
            ],
            'fields': ['id'],
            'limit': 1,
          },
        });
        if (hostelStudentResponse.isNotEmpty) {
          domain = [
            ['hostel_user', '=', hostelStudentResponse[0]['id']]
          ];
        }
      }

      final response = await widget.client.callKw({
        'model': 'student.complaint',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'context': {'bin_size': true},
          'domain': domain,
          'fields': [
            'hostel_user',
            'student_code',
            'hostel',
            'room',
            'complaint_title',
            'complaint_date',
            'complaint_type',
            'state',
            'id'
          ],
          'order': 'id desc',
          'limit': 50,
        },
      });

      return response;
    } catch (e) {
      print('Error fetching complaint records: $e');
      return [];
    }
  }

  /// "Name (CODE)" — the many2one used to be split on a comma, which left
  /// a stray "]" on the name and dropped the student's id/code.
  String _hostelUser(dynamic record) {
    final name = odooText(record['hostel_user']);
    final code = odooText(record['student_code']);
    if (name.isEmpty) return code;
    return code.isEmpty ? name : '$name ($code)';
  }

  Widget _buildFilterRow(List<dynamic> records) {
    // Distinct, non-empty state values actually present in the data —
    // whatever your Odoo instance's states turn out to be, in the order
    // they're first seen.
    final states = <String>[];
    for (final r in records) {
      final s = (r['state'] ?? '').toString();
      if (s.isNotEmpty && !states.contains(s)) states.add(s);
    }
    if (states.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            AppFilterChip(
              label: 'All',
              selected: _selectedState == null,
              color: AppColors.primary,
              onTap: () => setState(() => _selectedState = null),
            ),
            ...states.map((s) => AppFilterChip(
                  label: s,
                  selected: _selectedState == s,
                  color: AppColors.statusColor(s),
                  onTap: () => setState(() => _selectedState = s),
                )),
          ],
        ),
      ),
    );
  }

  Widget buildComplaintList(List<dynamic> records) {
    final filtered = _selectedState == null
        ? records
        : records.where((r) => (r['state'] ?? '').toString() == _selectedState).toList();

    if (filtered.isEmpty) {
      return EmptyState(
        message: _selectedState == null
            ? 'No complaint records available'
            : 'No complaints with status "$_selectedState"',
        icon: Icons.report_problem_outlined,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 88),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final record = filtered[index] as Map<String, dynamic>;
        final hostelUser = _hostelUser(record);
        final state = (record['state'] ?? '').toString();

        return AppCard(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => ComplaintDetailForm(
                  client: widget.client,
                  complaintId: record['id'],
                ),
              ),
            );
          },
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.danger.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.report_problem_outlined,
                    color: AppColors.danger, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            hostelUser.isNotEmpty ? hostelUser : 'Unknown',
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (state.isNotEmpty) StatusPill(label: state),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (odooHas(record['complaint_title']))
                      DetailRow(
                        icon: Icons.title_outlined,
                        label: 'Title',
                        value: odooText(record['complaint_title']),
                      ),
                    DetailRow(
                      icon: Icons.category_outlined,
                      label: 'Type',
                      value: odooText(record['complaint_type']),
                    ),
                    if (odooHas(record['hostel']))
                      DetailRow(
                        icon: Icons.apartment_outlined,
                        label: 'Hostel',
                        value: odooText(record['hostel']),
                      ),
                    DetailRow(
                      icon: Icons.meeting_room_outlined,
                      label: 'Room',
                      value: odooText(record['room']),
                    ),
                    if (odooHas(record['complaint_date']))
                      DetailRow(
                        icon: Icons.calendar_today_outlined,
                        label: 'Date',
                        value: odooText(record['complaint_date']),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textSecondary),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Complaint List'),
      ),
      body: AppScreenBackground(
        child: FutureBuilder<List<dynamic>>(
          future: _complaintRecords,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return const EmptyState(
                message: 'No complaint records available',
                icon: Icons.report_problem_outlined,
              );
            } else {
              final records = snapshot.data!;
              return Column(
                children: [
                  _buildFilterRow(records),
                  Expanded(child: buildComplaintList(records)),
                ],
              );
            }
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => AddComplaint(client: widget.client),
            ),
          );
          _refresh();
        },
        child: Icon(Icons.add),
      ),
    );
  }
}
