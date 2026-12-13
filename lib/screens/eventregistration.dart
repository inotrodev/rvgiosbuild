import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Event Registrations — organized into Upcoming / Ongoing / Past sub-tabs
/// (computed from the registered event's start/end dates), so the student
/// sees the registrations that still need their attention (upcoming) ahead
/// of ones that already happened.
class EventRegistrationScreen extends StatefulWidget {
  final OdooClient client;

  const EventRegistrationScreen({Key? key, required this.client}) : super(key: key);

  @override
  _EventRegistrationScreenState createState() => _EventRegistrationScreenState();
}

class _EventRegistrationScreenState extends State<EventRegistrationScreen> {
  List<dynamic> eventRegistrations = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchEventRegistrations();
  }

  /// Optional model fields that may or may not exist on this database's
  /// `school.event.registration` — discovered at runtime via `fields_get`
  /// so asking for a missing one can't break the whole list.
  String? _priorityField;
  String? _eventIdField;

  Future<void> _discoverOptionalFields() async {
    try {
      final fields = await widget.client.callKw({
        'model': 'school.event.registration',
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
          break;
        }
      }
      for (final f in ['event_id', 'event_code', 'event_seq', 'event_sequence']) {
        if (fields.containsKey(f)) {
          _eventIdField = f;
          break;
        }
      }
    } catch (e) {
      print('Error discovering registration fields: $e');
    }
  }

  Future<void> _fetchEventRegistrations() async {
    try {
      await _discoverOptionalFields();
      final response = await widget.client.callKw({
        'model': 'school.event.registration',
        'method': 'search_read',
        'args': [[]],
        'kwargs': {
          'fields': [
            'state', 'part_name_id', 'student_standard_id', 'name', 'reg_date',
            'event_documents', 'event_name', 'event_category', 'event_type_new',
            'event_banner_image', 'start_date', 'end_date', 'description',
            'event_status', 'event_location', 'url', 'attendance', 'reason',
            if (_priorityField != null) _priorityField!,
            if (_eventIdField != null) _eventIdField!,
          ],
          'context': {'bin_size': true},
        },
      });
      setState(() {
        eventRegistrations = response;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching event registrations: $e');
      setState(() {
        isLoading = false;
      });
    }
  }

  Future<void> _handleAttend(int registrationId) async {
    try {
      await widget.client.callKw({
        'model': 'school.event.registration',
        'method': 'regi_Attend',
        'kwargs': {},
        'args': [registrationId],
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Successfully marked as Attend')),
      );
      _fetchEventRegistrations(); // Refresh the list after the update
    } catch (e) {
      print('Error updating registration to Attend: $e');
    }
  }

  Future<void> _showNotAttendDialog(int registrationId) async {
    TextEditingController reasonController = TextEditingController();

    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('Provide Reason for Not Attending',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          content: TextField(
            controller: reasonController,
            decoration: InputDecoration(hintText: 'Enter reason here'),
            maxLines: 3,
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(); // Close the dialog
              },
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                String reason = reasonController.text.trim();
                if (reason.isNotEmpty) {
                  await _updateReasonAndNotAttend(registrationId, reason);
                  Navigator.of(context).pop(); // Close the dialog
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Reason cannot be empty')),
                  );
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              child: Text('Submit'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _updateReasonAndNotAttend(int registrationId, String reason) async {
    try {
      // First, call the write method to update the reason
      await widget.client.callKw({
        'model': 'school.event.registration',
        'method': 'write',
        'args': [[registrationId], {'reason': reason}],
        'kwargs': {},
      });

      // Then call the not_attend method
      await widget.client.callKw({
        'model': 'school.event.registration',
        'method': 'regi_not_attend',
        'args': [registrationId],
        'kwargs': {},
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Successfully marked as Not Attend')),
      );
      _fetchEventRegistrations(); // Refresh the list after the update
    } catch (e) {
      print('Error updating registration to Not Attend: $e');
    }
  }

  String _formatDate(dynamic value) {
    final dateTime = _parse(value);
    if (dateTime == null) return '';
    return DateFormat('dd MMM yyyy').format(dateTime);
  }

  /// Empty Odoo fields come back as `false` and many2one as `[id, name]` —
  /// both used to be printed raw ("false", "1, Name").
  String _toString(dynamic value) => odooText(value);

  DateTime? _parse(dynamic v) {
    if (v == null || v == false) return null;
    return DateTime.tryParse(v.toString());
  }

  /// Buckets a registration into 'upcoming' / 'ongoing' / 'past' from the
  /// registered event's start/end dates. Registrations with no parsable
  /// dates default to 'upcoming' so they stay visible instead of silently
  /// disappearing.
  String _bucket(dynamic reg) {
    final start = _parse(reg['start_date']);
    final end = _parse(reg['end_date']);
    if (start == null && end == null) return 'upcoming';
    final effectiveStart = start ?? end!;
    var effectiveEnd = end ?? start!;
    // A date-only end ("2026-10-20") means the whole of that day — without
    // this an event vanished into "past" at 00:00 on its final day.
    final rawEnd = odooHas(reg['end_date'])
        ? odooText(reg['end_date'])
        : odooText(reg['start_date']);
    if (rawEnd.length <= 10) effectiveEnd = effectiveEnd.add(const Duration(days: 1));
    final now = DateTime.now();
    if (now.isBefore(effectiveStart)) return 'upcoming';
    if (now.isAfter(effectiveEnd)) return 'past';
    return 'ongoing';
  }

  List<dynamic> _forBucket(String bucket) {
    final list = eventRegistrations.where((r) => _bucket(r) == bucket).toList();
    if (bucket == 'past') {
      list.sort((a, b) => (_parse(b['start_date']) ?? DateTime(0))
          .compareTo(_parse(a['start_date']) ?? DateTime(0)));
    } else {
      list.sort((a, b) => (_parse(a['start_date']) ?? DateTime(0))
          .compareTo(_parse(b['start_date']) ?? DateTime(0)));
    }
    return list;
  }

  Color _bucketColor(String bucket) {
    switch (bucket) {
      case 'ongoing':
        return AppColors.success;
      case 'past':
        return AppColors.textSecondary;
      default:
        return AppColors.primary;
    }
  }

  Widget _buildRegistrationCard(dynamic eventRegistration, String bucket) {
    final color = _bucketColor(bucket);
    final state = _toString(eventRegistration['state']);
    final location = _toString(eventRegistration['event_location']);
    final url = _toString(eventRegistration['url']);
    final description = _toString(eventRegistration['description']);
    final attendance = _toString(eventRegistration['attendance']);
    final reason = _toString(eventRegistration['reason']);
    final eventName = _toString(eventRegistration['event_name']);
    final priority =
        _priorityField == null ? '' : odooLabel(eventRegistration[_priorityField!]);
    // Event ID: the linked event's id (many2one) or its code when the model
    // has one; the registration's own id is the last resort so the row is
    // never blank.
    final eventIdRaw = _eventIdField == null ? null : eventRegistration[_eventIdField!];
    final eventId = odooId(eventIdRaw) != null
        ? '${odooId(eventIdRaw)}'
        : (odooHas(eventIdRaw) ? odooText(eventIdRaw) : '${eventRegistration['id']}');

    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EventDateBadge(date: _parse(eventRegistration['start_date']), color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _toString(eventRegistration['name']),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (state.isNotEmpty) StatusPill(label: state),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  children: [
                    if (_toString(eventRegistration['event_category']).isNotEmpty)
                      AppTag(
                        label: _toString(eventRegistration['event_category']),
                        icon: Icons.label_outline,
                        color: AppColors.warning,
                      ),
                    if (_toString(eventRegistration['event_type_new']).isNotEmpty)
                      AppTag(
                        label: _toString(eventRegistration['event_type_new']),
                        icon: Icons.category_outlined,
                        color: AppColors.info,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                if (eventName.isNotEmpty)
                  DetailRow(
                    icon: Icons.event_outlined,
                    label: 'Event Name',
                    value: eventName,
                  ),
                DetailRow(
                  icon: Icons.numbers_outlined,
                  label: 'Event ID',
                  value: eventId,
                ),
                if (priority.isNotEmpty)
                  DetailRow(
                    icon: Icons.priority_high_outlined,
                    label: 'Priority',
                    value: priority,
                  ),
                DetailRow(
                  icon: Icons.calendar_today_outlined,
                  label: 'Start Date',
                  value: _formatDate(eventRegistration['start_date']),
                ),
                DetailRow(
                  icon: Icons.event_busy_outlined,
                  label: 'End Date',
                  value: _formatDate(eventRegistration['end_date']),
                ),
                if (location.isNotEmpty)
                  DetailRow(
                    icon: Icons.location_on_outlined,
                    label: 'Location',
                    value: location,
                  ),
                if (url.isNotEmpty)
                  DetailRow(
                    icon: Icons.link_outlined,
                    label: 'URL',
                    value: url,
                  ),
                if (description.isNotEmpty)
                  DetailRow(
                    icon: Icons.description_outlined,
                    label: 'Description',
                    value: description,
                  ),
                if (attendance.isNotEmpty)
                  DetailRow(
                    icon: Icons.how_to_reg_outlined,
                    label: 'Attendance',
                    value: attendance,
                  ),
                if (reason.isNotEmpty)
                  DetailRow(
                    icon: Icons.info_outline,
                    label: 'Reason',
                    value: reason,
                  ),
                const SizedBox(height: 12),
                ApproveRejectRow(
                  approveLabel: 'Attend',
                  rejectLabel: 'Not Attend',
                  onApprove: () => _handleAttend(eventRegistration['id']),
                  onReject: () => _showNotAttendDialog(eventRegistration['id']),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody(String bucket, String emptyMessage, IconData emptyIcon) {
    final list = _forBucket(bucket);
    if (list.isEmpty) {
      return EmptyState(message: emptyMessage, icon: emptyIcon);
    }
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      itemCount: list.length,
      itemBuilder: (context, index) => _buildRegistrationCard(list[index], bucket),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Past events are intentionally not listed — only what's still
    // upcoming or happening now.
    final hasCurrent = eventRegistrations.any((r) => _bucket(r) != 'past');
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Event Registrations'),
          bottom: const TabBar(
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'Upcoming'),
              Tab(text: 'Ongoing'),
            ],
          ),
        ),
        body: AppScreenBackground(
          child: isLoading
              ? const LoadingView()
              : !hasCurrent
                  ? const EmptyState(
                      message: 'No upcoming or ongoing events',
                      icon: Icons.event_available_outlined,
                    )
                  : TabBarView(
                      children: [
                        _buildTabBody('upcoming', 'No upcoming registrations', Icons.event_outlined),
                        _buildTabBody('ongoing', 'No registrations happening right now',
                            Icons.event_available_outlined),
                      ],
                    ),
        ),
      ),
    );
  }
}
