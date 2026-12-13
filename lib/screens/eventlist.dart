import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:untitled/screens/eventdetails.dart'; // Create this screen similar to AddComplaint
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Events — organized into Upcoming / Ongoing / Past sub-tabs (computed
/// from each event's start/end dates) so the most relevant events surface
/// first instead of one long mixed list.
class EventListingScreen extends StatefulWidget {
  final OdooClient client;

  const EventListingScreen({Key? key, required this.client}) : super(key: key);

  @override
  _EventListingScreenState createState() => _EventListingScreenState();
}

class _EventListingScreenState extends State<EventListingScreen> {
  List<dynamic> events = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchEvents();
  }

  Future<void> _fetchEvents() async {
    try {
      final response = await widget.client.callKw({
        'model': 'school.event',
        'method': 'search_read',
        'args': [[]],
        'kwargs': {
          'fields': ['name', 'start_date', 'end_date', 'event_type_new','event_category','state', 'contact_per_id', 'part_ids'],
          'order': 'start_date desc',
        },
      });
      setState(() {
        events = response;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching events: $e');
      setState(() {
        isLoading = false;
      });
    }
  }

  String _formatDate(dynamic value) {
    final dateTime = _parse(value);
    if (dateTime == null) return '';
    return DateFormat('dd MMM yyyy').format(dateTime);
  }

  DateTime? _parse(dynamic v) {
    if (v == null || v == false) return null;
    return DateTime.tryParse(v.toString());
  }

  /// Buckets an event into 'upcoming' / 'ongoing' / 'past' from its
  /// start/end dates. Events with no parsable dates default to 'upcoming'
  /// so they stay visible instead of silently disappearing.
  String _bucket(dynamic event) {
    final start = _parse(event['start_date']);
    final end = _parse(event['end_date']);
    if (start == null && end == null) return 'upcoming';
    final effectiveStart = start ?? end!;
    var effectiveEnd = end ?? start!;
    // A date-only end means the whole of that day.
    final rawEnd = odooHas(event['end_date'])
        ? odooText(event['end_date'])
        : odooText(event['start_date']);
    if (rawEnd.length <= 10) effectiveEnd = effectiveEnd.add(const Duration(days: 1));
    final now = DateTime.now();
    if (now.isBefore(effectiveStart)) return 'upcoming';
    if (now.isAfter(effectiveEnd)) return 'past';
    return 'ongoing';
  }

  List<dynamic> _forBucket(String bucket) {
    final list = events.where((e) => _bucket(e) == bucket).toList();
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

  Widget _buildEventCard(dynamic event, String bucket) {
    final color = _bucketColor(bucket);
    return AppCard(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => EventDetailScreen(
              client: widget.client,
              eventId: event['id'],
            ),
          ),
        );
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EventDateBadge(date: _parse(event['start_date']), color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        odooText(event['name']),
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (odooHas(event['state'])) StatusPill(label: odooLabel(event['state'])),
                  ],
                ),
                const SizedBox(height: 6),
                DetailRow(
                  icon: Icons.numbers_outlined,
                  label: 'Event ID',
                  value: '${event['id']}',
                ),
                DetailRow(
                  icon: Icons.calendar_today_outlined,
                  label: 'Start',
                  value: _formatDate(event['start_date']),
                ),
                DetailRow(
                  icon: Icons.event_busy_outlined,
                  label: 'End',
                  value: _formatDate(event['end_date']),
                ),
                const SizedBox(height: 4),
                Wrap(
                  children: [
                    if (odooHas(event['event_type_new']))
                      AppTag(
                        label: odooText(event['event_type_new']),
                        icon: Icons.category_outlined,
                        color: AppColors.info,
                      ),
                    if (odooHas(event['event_category']))
                      AppTag(
                        label: odooText(event['event_category']),
                        icon: Icons.label_outline,
                        color: AppColors.warning,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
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
      itemBuilder: (context, index) => _buildEventCard(list[index], bucket),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Past events are intentionally not listed.
    final hasCurrent = events.any((e) => _bucket(e) != 'past');
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Events'),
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
                      icon: Icons.event_outlined,
                    )
                  : TabBarView(
                      children: [
                        _buildTabBody('upcoming', 'No upcoming events', Icons.event_outlined),
                        _buildTabBody(
                            'ongoing', 'No events happening right now', Icons.event_available_outlined),
                      ],
                    ),
        ),
      ),
    );
  }
}
