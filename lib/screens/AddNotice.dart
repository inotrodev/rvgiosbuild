import 'package:flutter/material.dart';
import 'package:html/parser.dart' show parse;
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/DownloadAttachmentPdf.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class NoticeDetail extends StatefulWidget {
  final OdooClient client;
  final int noticeId;

  const NoticeDetail({Key? key, required this.client, required this.noticeId}) : super(key: key);

  @override
  _NoticeDetailState createState() => _NoticeDetailState();
}

class _NoticeDetailState extends State<NoticeDetail> {
  late Future<Map<String, dynamic>> _noticeDetails;
  int? _attachmentId;

  @override
  void initState() {
    super.initState();
    _noticeDetails = fetchNoticeDetails(widget.noticeId);
  }

  Future<Map<String, dynamic>> fetchNoticeDetails(int noticeId) async {
    try {
      final response = await widget.client.callKw({
        'model': 'notices.master',
        'method': 'read',
        'args': [
          [noticeId]
        ],
        'kwargs': {
          'fields': [
            'name',
            'event_date',
            'end_date',
            'event_for',
            'x_description',
            'attachment'
          ],
        },
      });

      if (response.isNotEmpty) {
        final notice = response[0] as Map<String, dynamic>;

        if (notice['attachment'] != null) {
          final attachmentResponse = await widget.client.callKw({
            'model': 'ir.attachment',
            'method': 'search_read',
            'args': [
              [['res_field', '=', 'attachment'], ['res_id', '=', noticeId]]
            ],
            'kwargs': {
              'fields': ['id'],
            },
          });

          if (attachmentResponse.isNotEmpty) {
            notice['attachment_id'] = attachmentResponse[0]['id'];
          }
        }

        return notice;
      } else {
        throw Exception('Notice not found');
      }
    } catch (e) {
      print('Error fetching notice details: $e');
      throw e;
    }
  }

  /// notices.master.x_description is stored as HTML — strip tags down to
  /// plain text since the app doesn't render HTML views.
  String _plainDescription(Map<String, dynamic> notice) {
    final raw = notice['x_description'];
    if (raw == null || raw == false) return '';
    return parse(raw.toString()).body?.text.trim() ?? '';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Notice Detail'),
      ),
      body: AppScreenBackground(
        child: FutureBuilder<Map<String, dynamic>>(
          future: _noticeDetails,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            } else if (!snapshot.hasData) {
              return const EmptyState(message: 'Notice details not available');
            } else {
              final notice = snapshot.data!;
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: AppCard(
                  margin: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${notice['name'] ?? ''}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const Divider(),
                      DetailRow(
                        icon: Icons.calendar_today_outlined,
                        label: 'Notice Date',
                        value: '${notice['event_date'] ?? ''}',
                      ),
                      DetailRow(
                        icon: Icons.event_busy_outlined,
                        label: 'End Date',
                        value: '${notice['end_date'] ?? ''}',
                      ),
                      DetailRow(
                        icon: Icons.groups_outlined,
                        label: 'Notice For',
                        value: '${notice['event_for'] ?? ''}',
                      ),
                      if (_plainDescription(notice).isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          _plainDescription(notice),
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.textPrimary,
                            height: 1.4,
                          ),
                        ),
                      ],
                      if (notice.containsKey('attachment_id')) ...[
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => DownloadAttachmentPdf(
                                    client: widget.client,
                                    attachmentId: notice['attachment_id'],
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.download_outlined, size: 18),
                            label: Text('Download Attachment'),
                          ),
                        ),
                      ],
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
