import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/leaveform.dart'; // Import the LeaveFormScreen
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Leave Requests — organized into Upcoming / Ongoing / Past sub-tabs
/// (computed from each request's from/to dates), matching the same pattern
/// used for Events, so the requests that matter right now surface first.
class LeaveScreen extends StatefulWidget {
  final OdooClient client; // Accept OdooClient as a parameter

  const LeaveScreen({Key? key, required this.client}) : super(key: key);

  @override
  _LeaveScreenState createState() => _LeaveScreenState();
}

class _LeaveScreenState extends State<LeaveScreen> {
  late Future<List<dynamic>> _leaveRecords;

  /// Whether the student already has an upcoming or ongoing leave request
  /// — while true, they're blocked from submitting another one, since
  /// only one active leave at a time makes sense.
  bool _hasActiveLeave = false;

  @override
  void initState() {
    super.initState();
    _leaveRecords = fetchLeaveRecords();
  }

  void _refresh() {
    setState(() => _leaveRecords = fetchLeaveRecords());
  }

  /// Resolves the logged-in student's `hostel.student` record id, the
  /// value `student.leave.hostel_user` is a many2one to — needed so this
  /// screen (and the active-leave check) only look at the current
  /// student's own requests, not every student's. Matches via
  /// `student_id = <student.student id>` — [SessionHelper.getStudentId],
  /// resolved at login and confirmed working — not the raw logged-in
  /// user id (matching on that directly found nothing).
  Future<int?> _resolveHostelStudentId() async {
    try {
      final studentID = await SessionHelper.getStudentId();
      if (studentID == null) return null;

      final response = await widget.client.callKw({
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
      if (response.isEmpty) return null;
      return response[0]['id'] as int;
    } catch (e) {
      print('Error resolving hostel student id: $e');
      return null;
    }
  }

  /// A rejected/cancelled leave shouldn't count toward the "already have
  /// an active leave" block.
  bool _isBlockingState(dynamic state) {
    final s = (state ?? '').toString().toLowerCase();
    return !s.contains('reject') && !s.contains('cancel');
  }

  Future<List<dynamic>> fetchLeaveRecords() async {
    try {
      final hostelStudentId = await _resolveHostelStudentId();
      final domain = hostelStudentId != null
          ? [
              ['hostel_user', '=', hostelStudentId]
            ]
          : <dynamic>[];

      final response = await widget.client.callKw({
        'model': 'student.leave',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'context': {'bin_size': true},
          'domain': domain,
          'fields': [
            'student_code',
            'current_date',
            'hostel_user',
            'leave_type',
            'from_date',
            'to_date',
            'state',
          ],
          'order': 'from_date desc',
          'limit': 50,
        },
      });

      final hasActive = response.any((r) =>
          (_bucket(r) == 'upcoming' || _bucket(r) == 'ongoing') && _isBlockingState(r['state']));
      if (mounted) setState(() => _hasActiveLeave = hasActive);

      return response;
    } catch (e) {
      print('Error fetching leave records: $e');
      return [];
    }
  }

  DateTime? _parse(dynamic v) {
    if (v == null || v == false) return null;
    return DateTime.tryParse(v.toString());
  }

  /// Buckets a leave request into 'upcoming' / 'ongoing' / 'past' from its
  /// from/to dates. Requests with no parsable dates default to 'upcoming'
  /// so they stay visible instead of silently disappearing.
  String _bucket(dynamic record) {
    final start = _parse(record['from_date']);
    final end = _parse(record['to_date']);
    if (start == null && end == null) return 'upcoming';
    final effectiveStart = start ?? end!;
    final effectiveEnd = end ?? start!;
    final now = DateTime.now();
    if (now.isBefore(effectiveStart)) return 'upcoming';
    if (now.isAfter(effectiveEnd)) return 'past';
    return 'ongoing';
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

  List<dynamic> _forBucket(List<dynamic> records, String bucket) {
    final list = records.where((r) => _bucket(r) == bucket).toList();
    if (bucket == 'past') {
      list.sort((a, b) => (_parse(b['from_date']) ?? DateTime(0))
          .compareTo(_parse(a['from_date']) ?? DateTime(0)));
    } else {
      list.sort((a, b) => (_parse(a['from_date']) ?? DateTime(0))
          .compareTo(_parse(b['from_date']) ?? DateTime(0)));
    }
    return list;
  }

  /// "Name (CODE)" — splitting the many2one on a comma left a stray "]"
  /// on the name and dropped the student's code.
  String _hostelUser(dynamic record) {
    final name = odooText(record['hostel_user']);
    final code = odooText(record['student_code']);
    if (name.isEmpty) return code;
    return code.isEmpty ? name : '$name ($code)';
  }

  String _dateText(dynamic v) {
    final d = _parse(v);
    if (d == null) return odooText(v);
    return DateFormat('dd MMM yyyy').format(d);
  }

  Widget _buildLeaveCard(dynamic record, String bucket) {
    final color = _bucketColor(bucket);
    final hostelUser = _hostelUser(record);

    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EventDateBadge(date: _parse(record['from_date']), color: color),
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
                    if (odooHas(record['leave_type']))
                      StatusPill(
                        label: odooLabel(record['leave_type']),
                        color: AppColors.primary,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                DetailRow(
                  icon: Icons.category_outlined,
                  label: 'Leave Type',
                  value: odooLabel(record['leave_type']),
                ),
                DetailRow(
                  icon: Icons.calendar_today_outlined,
                  label: 'From',
                  value: _dateText(record['from_date']),
                ),
                DetailRow(
                  icon: Icons.event_outlined,
                  label: 'To',
                  value: _dateText(record['to_date']),
                ),
                if (odooHas(record['state']))
                  DetailRow(
                    icon: Icons.flag_outlined,
                    label: 'Status',
                    value: odooLabel(record['state']),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody(
      List<dynamic> records, String bucket, String emptyMessage, IconData emptyIcon) {
    final list = _forBucket(records, bucket);
    if (list.isEmpty) {
      return EmptyState(message: emptyMessage, icon: emptyIcon);
    }
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 88),
      itemCount: list.length,
      itemBuilder: (context, index) => _buildLeaveCard(list[index], bucket),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Leave Requests'),
          bottom: const TabBar(
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'Upcoming'),
              Tab(text: 'Ongoing'),
              Tab(text: 'Past'),
            ],
          ),
        ),
        body: AppScreenBackground(
          child: Column(
            children: [
              if (_hasActiveLeave)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warningLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.warning.withOpacity(0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: AppColors.warning, size: 20),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'You already have an upcoming or ongoing leave. You can apply for a new one once it ends.',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: FutureBuilder<List<dynamic>>(
                  future: _leaveRecords,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const LoadingView();
                    } else if (snapshot.hasError) {
                      return ErrorView(message: 'Error: ${snapshot.error}');
                    } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
                      return const EmptyState(
                        message: 'No leave records available',
                        icon: Icons.assignment_outlined,
                      );
                    }

                    final records = snapshot.data!;
                    return TabBarView(
                      children: [
                        _buildTabBody(records, 'upcoming', 'No upcoming leave requests',
                            Icons.assignment_outlined),
                        _buildTabBody(records, 'ongoing', 'No leave in progress right now',
                            Icons.beach_access_outlined),
                        _buildTabBody(
                            records, 'past', 'No past leave requests', Icons.history_outlined),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: _hasActiveLeave ? AppColors.textSecondary : null,
          onPressed: _hasActiveLeave
              ? () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          'You already have an upcoming or ongoing leave request. Please wait until it ends before applying for a new one.'),
                    ),
                  );
                }
              : () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => LeaveFormScreen(client: widget.client),
                    ),
                  );
                  _refresh();
                },
          icon: Icon(_hasActiveLeave ? Icons.block : Icons.add),
          label: Text(_hasActiveLeave ? 'Leave Active' : 'Add Leave'),
        ),
      ),
    );
  }
}
