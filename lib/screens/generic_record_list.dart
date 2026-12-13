import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// A model-agnostic filtered list — used for dashboard tiles whose target
/// model's field schema isn't fully known yet, so it only relies on `id`
/// and the universal `display_name` computed field rather than guessing
/// field names that could error out.
class GenericRecordList extends StatefulWidget {
  final OdooClient client;
  final String title;
  final String model;
  final List<dynamic> domain;

  const GenericRecordList({
    Key? key,
    required this.client,
    required this.title,
    required this.model,
    required this.domain,
  }) : super(key: key);

  @override
  State<GenericRecordList> createState() => _GenericRecordListState();
}

class _GenericRecordListState extends State<GenericRecordList> {
  late Future<List<dynamic>> _records;

  @override
  void initState() {
    super.initState();
    _records = _fetchRecords();
  }

  Future<List<dynamic>> _fetchRecords() async {
    try {
      final response = await widget.client.callKw({
        'model': widget.model,
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': widget.domain,
          'fields': ['display_name'],
          'order': 'id desc',
          'limit': 2000,
        },
      });
      return response;
    } catch (e) {
      print('Error fetching ${widget.model} records: $e');
      return [];
    }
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
                  message: 'No records match this filter', icon: Icons.inbox_outlined);
            }

            final records = snapshot.data!;
            return ListView.builder(
              padding: const EdgeInsets.only(top: 8, bottom: 24),
              itemCount: records.length,
              itemBuilder: (context, index) {
                final r = records[index];
                return AppCard(
                  child: Text(
                    (r['display_name'] ?? 'Record #${r['id']}').toString(),
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
