import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class EventDetailScreen extends StatefulWidget {
  final OdooClient client;
  final int eventId;

  const EventDetailScreen({Key? key, required this.client, required this.eventId}) : super(key: key);

  @override
  _EventDetailScreenState createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  Map<String, dynamic>? event;
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchEventDetail();
  }

  String? _priorityField;

  /// Priority isn't guaranteed to exist under a fixed name on this
  /// database's `school.event` — find it via `fields_get` so a missing
  /// field can't break the whole read.
  Future<void> _discoverPriorityField() async {
    try {
      final fields = await widget.client.callKw({
        'model': 'school.event',
        'method': 'fields_get',
        'args': [],
        'kwargs': {
          'attributes': ['type']
        },
      });
      if (fields is! Map) return;
      for (final f in ['priority', 'event_priority', 'x_priority']) {
        if (fields.containsKey(f)) {
          _priorityField = f;
          return;
        }
      }
    } catch (e) {
      print('Error discovering event priority field: $e');
    }
  }

  Future<void> _fetchEventDetail() async {
    try {
      await _discoverPriorityField();
      final response = await widget.client.callKw({
        'model': 'school.event',
        'method': 'read',
        'args': [[widget.eventId]],
        'kwargs': {
          'fields': [
            'name',
            'start_date',
            'end_date',
            'state',
            'contact_per_id',
            'part_ids',
            if (_priorityField != null) _priorityField!,
          ],
        },
      });
      setState(() {
        event = response.isNotEmpty ? response[0] : null;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching event detail: $e');
      setState(() {
        isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Event Detail'),
      ),
      body: AppScreenBackground(
        child: isLoading
            ? const LoadingView()
            : event == null
                ? const EmptyState(message: 'Event not found', icon: Icons.event_busy_outlined)
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    child: AppCard(
                      margin: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(odooText(event!['name']),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              )),
                          const Divider(),
                          DetailRow(
                            icon: Icons.event_outlined,
                            label: 'Event Name',
                            value: odooText(event!['name']),
                          ),
                          DetailRow(
                            icon: Icons.numbers_outlined,
                            label: 'Event ID',
                            value: '${event!['id'] ?? widget.eventId}',
                          ),
                          if (_priorityField != null && odooHas(event![_priorityField!]))
                            DetailRow(
                              icon: Icons.priority_high_outlined,
                              label: 'Priority',
                              value: odooLabel(event![_priorityField!]),
                            ),
                          DetailRow(
                            icon: Icons.calendar_today_outlined,
                            label: 'Start Date',
                            value: odooText(event!['start_date']),
                          ),
                          DetailRow(
                            icon: Icons.event_busy_outlined,
                            label: 'End Date',
                            value: odooText(event!['end_date']),
                          ),
                          DetailRow(
                            icon: Icons.flag_outlined,
                            label: 'State',
                            value: odooLabel(event!['state']),
                          ),
                          // many2one → just the person's name, not
                          // "[12, Name]" / "false".
                          DetailRow(
                            icon: Icons.person_outline,
                            label: 'Contact Person',
                            value: odooText(event!['contact_per_id']),
                          ),
                          DetailRow(
                            icon: Icons.groups_outlined,
                            label: 'Participants',
                            value: event!['part_ids'] is List && (event!['part_ids'] as List).isNotEmpty
                                ? '${(event!['part_ids'] as List).length}'
                                : '',
                          ),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }
}
