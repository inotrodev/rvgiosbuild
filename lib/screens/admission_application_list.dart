import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/application_detail.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Filtered list of `student.application` records for one admin dashboard
/// tile — reached by tapping a tile on [AdmissionDashboardScreen]. Shows a
/// summary card per application; tapping a card opens the full
/// [ApplicationDetailScreen] read-only view.
class AdmissionApplicationList extends StatefulWidget {
  final OdooClient client;
  final String title;
  final List<dynamic> domain;

  const AdmissionApplicationList({
    Key? key,
    required this.client,
    required this.title,
    required this.domain,
  }) : super(key: key);

  @override
  _AdmissionApplicationListState createState() => _AdmissionApplicationListState();
}

class _AdmissionApplicationListState extends State<AdmissionApplicationList> {
  late Future<List<dynamic>> _records;

  @override
  void initState() {
    super.initState();
    _records = fetchRecords();
  }

  Future<List<dynamic>> fetchRecords() async {
    try {
      final response = await widget.client.callKw({
        'model': 'student.application',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': widget.domain,
          'fields': [
            'form_no',
            'name',
            'middle_name',
            'last_name',
            'mobile_no',
            'email',
            'hostel_name',
            'state',
            'current_term',
          ],
          'order': 'id desc',
          'limit': 2000,
        },
      });
      return response;
    } catch (e) {
      print('Error fetching admission applications: $e');
      return [];
    }
  }

  /// Odoo many2one fields come back as `[id, name]`; plain fields as their
  /// raw value, empty fields as `false`.
  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  String _fullName(dynamic record) {
    final parts = [_val(record['name']), _val(record['middle_name']), _val(record['last_name'])]
        .where((p) => p.isNotEmpty);
    return parts.isEmpty ? 'Unknown' : parts.join(' ');
  }

  Widget _buildCard(dynamic record) {
    return AppCard(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ApplicationDetailScreen(
              client: widget.client,
              applicationId: record['id'] as int,
            ),
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _fullName(record),
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (_val(record['state']).isNotEmpty)
                StatusPill(label: _val(record['state'])),
            ],
          ),
          const SizedBox(height: 8),
          DetailRow(
            icon: Icons.numbers_outlined,
            label: 'Form No',
            value: _val(record['form_no']),
          ),
          DetailRow(
            icon: Icons.apartment_outlined,
            label: 'Hostel',
            value: _val(record['hostel_name']),
          ),
          DetailRow(
            icon: Icons.phone_outlined,
            label: 'Mobile',
            value: _val(record['mobile_no']),
          ),
          DetailRow(
            icon: Icons.email_outlined,
            label: 'Email',
            value: _val(record['email']),
          ),
          const SizedBox(height: 6),
          const Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('View full details',
                    style: TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
                SizedBox(width: 2),
                Icon(Icons.chevron_right, size: 16, color: AppColors.primaryDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: AppScreenBackground(
        child: FutureBuilder<List<dynamic>>(
          future: _records,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return const EmptyState(
                message: 'No applications match this filter',
                icon: Icons.assignment_outlined,
              );
            }

            final records = snapshot.data!;
            return ListView.builder(
              padding: const EdgeInsets.only(top: 8, bottom: 24),
              itemCount: records.length,
              itemBuilder: (context, index) => _buildCard(records[index]),
            );
          },
        ),
      ),
    );
  }
}
