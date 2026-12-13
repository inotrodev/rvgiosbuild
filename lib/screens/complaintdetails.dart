import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class ComplaintName extends StatefulWidget {
  final OdooClient client;
  final int complaintId;

  const ComplaintName({Key? key, required this.client, required this.complaintId}) : super(key: key);

  @override
  _ComplaintNameState createState() => _ComplaintNameState();
}

class _ComplaintNameState extends State<ComplaintName> {
  late Future<Map<String, dynamic>> _complaintDetails;

  @override
  void initState() {
    super.initState();
    _complaintDetails = fetchComplaintDetails(widget.complaintId);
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
          'fields': ['hostel_user','student_code', 'hostel', 'room', 'complaint_title', 'complaint_date', 'complaint_type', ''
              'x_sub_categoary', 'description', 'attachement', 'material_used', 'reference_no', 'x_feedback', 'x_food_quality', 'assignee_details'],
        },
      });

      if (response.isNotEmpty) {
        return response[0] as Map<String, dynamic>;
      } else {
        throw Exception('Complaint not found');
      }
    } catch (e) {
      print('Error fetching complaint details: $e');
      throw e;
    }
  }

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
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: AppCard(
                  margin: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${complaint['complaint_title'] ?? ''}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const Divider(),
                      DetailRow(label: 'User', value: '${complaint['hostel_user']}'),
                      DetailRow(label: 'Student Code', value: '${complaint['student_code']}'),
                      DetailRow(label: 'Hostel', value: '${complaint['hostel'][1]}'),
                      DetailRow(label: 'Room', value: '${complaint['room']}'),
                      DetailRow(label: 'Complaint Date', value: '${complaint['complaint_date']}'),
                      DetailRow(label: 'Complaint Type', value: '${complaint['complaint_type'][1]}'),
                      DetailRow(label: 'Sub Category', value: '${complaint['x_sub_categoary'][1]}'),
                      DetailRow(label: 'Description', value: '${complaint['description']}'),
                      DetailRow(label: 'Material Used', value: '${complaint['material_used']}'),
                      DetailRow(label: 'Reference No.', value: '${complaint['reference_no']}'),
                      DetailRow(label: 'Feedback', value: '${complaint['x_feedback']}'),
                      DetailRow(label: 'Food Quality', value: '${complaint['x_food_quality']}'),
                      DetailRow(label: 'Assignee Details', value: '${complaint['assignee_details']}'),
                    ],
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
  }
}
