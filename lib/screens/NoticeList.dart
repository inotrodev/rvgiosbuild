import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:html/parser.dart' show parse;
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:untitled/screens/AddNotice.dart'; // Create this screen similar to AddComplaint
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';
// Create this screen similar to ComplaintDetailForm

class NoticeList extends StatefulWidget {
  final OdooClient client;

  const NoticeList({Key? key, required this.client}) : super(key: key);

  @override
  _NoticeListState createState() => _NoticeListState();
}

class _NoticeListState extends State<NoticeList> {
  late Future<List<dynamic>> _noticeRecords;

  @override
  void initState() {
    super.initState();
    _noticeRecords = fetchNoticeRecords();
  }

  Future<List<dynamic>> fetchNoticeRecords() async {
    try {
      final today = DateTime.now().toIso8601String().split('T')[0];

      final response = await widget.client.callKw({
        'model': 'notices.master',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'context': {'bin_size': true},
          // Active notices: already started, and either open-ended or not
          // yet past their end date.
          'domain': [
            ['event_date', '<=', today],
            '|',
            ['end_date', '=', false],
            ['end_date', '>=', today],
          ],
          'fields': [
            'name',
            'event_date',
            'end_date',
            'event_for',
            'x_description',
            'id'
          ],
          'order': 'id desc',
          'limit': 30,
        },
      });

      return response;
    } catch (e) {
      print('Error fetching notice records: $e');
      return [];
    }
  }

  /// notices.master.x_description is stored as HTML — strip tags down to
  /// plain text for a short list preview.
  String _plainDescription(dynamic record) {
    final raw = record['x_description'];
    if (raw == null || raw == false) return '';
    final text = parse(raw.toString()).body?.text.trim() ?? '';
    return text;
  }

  Widget buildNoticeList(List<dynamic> records) {
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      itemCount: records.length,
      itemBuilder: (context, index) {
        final record = records[index] as Map<String, dynamic>;

        return AppCard(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => NoticeDetail(
                  client: widget.client,
                  noticeId: record['id'],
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
                  color: AppColors.primary.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.campaign_outlined,
                    color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record['name'] ?? 'Unknown',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (_plainDescription(record).isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        _plainDescription(record),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    DetailRow(
                      icon: Icons.calendar_today_outlined,
                      label: 'Notice Date',
                      value: '${record['event_date'] ?? ''}',
                    ),
                    DetailRow(
                      icon: Icons.event_busy_outlined,
                      label: 'End Date',
                      value: '${record['end_date'] ?? ''}',
                    ),
                    DetailRow(
                      icon: Icons.groups_outlined,
                      label: 'Notice For',
                      value: '${record['event_for'] ?? ''}',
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
        title: Text('Notice Board'),
      ),
      body: AppScreenBackground(
        child: FutureBuilder(
          future: _noticeRecords,
          builder: (context, AsyncSnapshot<List<dynamic>> snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return const EmptyState(
                message: 'No notice records available',
                icon: Icons.campaign_outlined,
              );
            } else {
              return buildNoticeList(snapshot.data!);
            }
          },
        ),
      ),
    );
  }
}
