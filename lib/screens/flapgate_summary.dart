import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/services/role_helper.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Flap Gate Summary — the student/employee's daily in/out swipe log,
/// pulled from `flafgate.summary` and organized into Today / This Week /
/// History sub-tabs (by record date), matching the same pattern used for
/// Leave requests.
class FlapgateSummaryScreen extends StatefulWidget {
  final OdooClient client;

  const FlapgateSummaryScreen({Key? key, required this.client}) : super(key: key);

  @override
  _FlapgateSummaryScreenState createState() => _FlapgateSummaryScreenState();
}

class _FlapgateSummaryScreenState extends State<FlapgateSummaryScreen> {
  late Future<List<dynamic>> _records;

  @override
  void initState() {
    super.initState();
    _records = fetchRecords();
  }

  /// Hostel admins (rectors) see the whole hostel's gate log; students only
  /// see their own.
  bool _isAdmin = false;

  Future<List<dynamic>> fetchRecords() async {
    try {
      final userId = await SessionHelper.getUserId();
      if (userId == null) return [];

      _isAdmin = await RoleHelper.isHostelRector(widget.client);

      List<dynamic> domain;
      int limit;
      if (_isAdmin) {
        domain = [];
        limit = 300;
      } else {
        // flafgate.summary.emp_code matches student.application.uid, not
        // the logged-in res.users id directly — so first resolve the
        // student's own application (owned via create_uid, same lookup as
        // ProfileScreen) to get its `uid` value, then use that to filter
        // the gate log.
        final application = await widget.client.callKw({
          'model': 'student.application',
          'method': 'search_read',
          'args': [],
          'kwargs': {
            'domain': [
              ['create_uid', '=', userId],
            ],
            'fields': ['uid'],
            'order': 'id desc',
            'limit': 1,
          },
        });

        if (application.isEmpty) return [];
        final rawUid = application[0]['uid'];
        if (rawUid == null || rawUid == false) return [];

        // student.application.uid is formatted with a hyphen (e.g.
        // "M-10736") while flafgate.summary.emp_code stores the same id
        // without one (e.g. "M10736") — strip it before matching.
        final empCode = rawUid.toString().replaceAll('-', '');
        domain = [
          ['emp_code', '=', empCode]
        ];
        limit = 90;
      }

      final response = await widget.client.callKw({
        'model': 'flafgate.summary',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'context': {'bin_size': true},
          'domain': domain,
          'fields': [
            'emp_code',
            'employee_name',
            'mobile',
            'email',
            'date',
            'first_in',
            'last_in',
            'first_out',
            'last_out',
            'all_in_entries',
            'all_out_entries',
          ],
          'order': 'date desc',
          'limit': limit,
        },
      });

      await _attachStudentDetails(response);
      return response;
    } catch (e) {
      print('Error fetching flap gate summary: $e');
      return [];
    }
  }

  /// The gate log only knows an employee name/code — map each row to its
  /// `student.student` record so the real student name, code, hostel and
  /// room can be shown. `emp_code` ("M10736") is the student code without
  /// the hyphen the student record may carry ("M-10736"), so both spellings
  /// are tried.
  Future<void> _attachStudentDetails(List<dynamic> records) async {
    try {
      final codes = <String>{};
      for (final r in records) {
        final c = _text(r, 'emp_code');
        if (c.isNotEmpty) codes.add(c);
      }
      if (codes.isEmpty) return;

      final variants = <String>{};
      for (final c in codes) {
        variants.add(c);
        final m = RegExp(r'^([A-Za-z]+)(\d+)$').firstMatch(c);
        if (m != null) variants.add('${m.group(1)}-${m.group(2)}');
      }

      final students = await widget.client.callKw({
        'model': 'student.student',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['student_code', 'in', variants.toList()]
          ],
          'fields': ['student_name', 'student_code', 'hostel_name', 'room_no'],
          'limit': 2000,
        },
      });

      final byCode = <String, dynamic>{};
      for (final s in students) {
        final code = odooText(s['student_code']).replaceAll('-', '');
        if (code.isNotEmpty) byCode[code] = s;
      }

      for (final r in records) {
        final s = byCode[_text(r, 'emp_code').replaceAll('-', '')];
        if (s == null) continue;
        r['student_name'] = odooText(s['student_name']);
        r['student_code'] = odooText(s['student_code']);
        r['hostel_name'] = odooText(s['hostel_name']);
        r['room_no'] = odooText(s['room_no']);
      }
    } catch (e) {
      // Enrichment only — the in/out log itself must still show.
      print('Error mapping gate records to students: $e');
    }
  }

  DateTime? _parse(dynamic v) {
    if (v == null || v == false) return null;
    return DateTime.tryParse(v.toString());
  }

  String _bucket(dynamic record) {
    final date = _parse(record['date']);
    if (date == null) return 'history';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    if (day == today) return 'today';
    if (today.difference(day).inDays <= 7) return 'week';
    return 'history';
  }

  List<dynamic> _forBucket(List<dynamic> records, String bucket) {
    final list = records.where((r) => _bucket(r) == bucket).toList();
    list.sort((a, b) =>
        (_parse(b['date']) ?? DateTime(0)).compareTo(_parse(a['date']) ?? DateTime(0)));
    return list;
  }

  String _text(dynamic record, String field) => odooText(record[field]);

  /// Extracts the 24-hour hour component from a gate-swipe time value,
  /// whichever shape it comes back as — an Odoo float-time (e.g. `9.5` =
  /// 09:30), a plain "HH:MM[:SS]" string, a "H:MM AM/PM" string, or a full
  /// datetime string. Returns null when it can't be read.
  int? _hourOf(dynamic value) {
    if (value == null || value == false) return null;
    if (value is num) return value.floor() % 24;

    final text = value.toString().trim();
    if (text.isEmpty) return null;

    final asDate =
        DateTime.tryParse(text.contains('-') ? text : '1970-01-01 $text');
    if (asDate != null) return asDate.hour;

    final match = RegExp(r'^(\d{1,2}):').firstMatch(text);
    if (match == null) return null;
    var hour = int.tryParse(match.group(1)!);
    if (hour == null) return null;
    final upper = text.toUpperCase();
    if (upper.contains('PM') && hour != 12) hour += 12;
    if (upper.contains('AM') && hour == 12) hour = 0;
    return hour % 24;
  }

  /// A record counts as "late coming" when the day's first in-swipe falls
  /// between midnight (00:00) and 5 AM.
  bool _isLateComing(dynamic record) {
    final hour = _hourOf(record['first_in']);
    return hour != null && hour < 5;
  }

  bool _isThisMonth(dynamic record) {
    final date = _parse(record['date']);
    if (date == null) return false;
    final now = DateTime.now();
    return date.year == now.year && date.month == now.month;
  }

  static const List<String> _monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String _shortDate(DateTime date) => '${date.day} ${_monthNames[date.month - 1]}';

  /// "Name (CODE)" — the real student name/code when the gate record could
  /// be mapped to a student, otherwise the gate system's own employee name.
  String _studentTitle(dynamic record) {
    final name = _text(record, 'student_name').isNotEmpty
        ? _text(record, 'student_name')
        : _text(record, 'employee_name');
    final code = _text(record, 'student_code').isNotEmpty
        ? _text(record, 'student_code')
        : _text(record, 'emp_code');
    if (name.isEmpty) return code.isNotEmpty ? code : 'Attendance';
    return code.isEmpty ? name : '$name ($code)';
  }

  Widget _buildRecordCard(dynamic record) {
    final date = _parse(record['date']);
    final isLate = _isLateComing(record);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EventDateBadge(date: date, color: isLate ? AppColors.danger : AppColors.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _studentTitle(record),
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (isLate) const StatusPill(label: 'Late', color: AppColors.danger),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_text(record, 'hostel_name').isNotEmpty)
                      DetailRow(
                        icon: Icons.apartment_outlined,
                        label: 'Hostel',
                        value: _text(record, 'hostel_name'),
                      ),
                    if (_text(record, 'room_no').isNotEmpty)
                      DetailRow(
                        icon: Icons.meeting_room_outlined,
                        label: 'Room',
                        value: _text(record, 'room_no'),
                      ),
                    if (_text(record, 'mobile').isNotEmpty)
                      DetailRow(
                        icon: Icons.phone_outlined,
                        label: 'Mobile',
                        value: _text(record, 'mobile'),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: DetailRow(
                            icon: Icons.login_outlined,
                            label: 'First In',
                            value: _text(record, 'first_in'),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: DetailRow(
                            icon: Icons.logout_outlined,
                            label: 'Last Out',
                            value: _text(record, 'last_out'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          DetailRow(label: 'Last In', value: _text(record, 'last_in')),
          DetailRow(label: 'First Out', value: _text(record, 'first_out')),
          DetailRow(label: 'All In Entries', value: _text(record, 'all_in_entries')),
          DetailRow(label: 'All Out Entries', value: _text(record, 'all_out_entries')),
        ],
      ),
    );
  }

  /// Highlighted banner showing this month's late-coming count (first
  /// in-swipe between midnight and 5 AM) plus a chip for each actual
  /// late-coming date, so it reads as an at-a-glance monthly tally
  /// rather than needing to scroll the full History tab to find them.
  Widget _buildLateComingBanner(List<dynamic> lateRecordsThisMonth) {
    if (lateRecordsThisMonth.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final monthLabel = _monthNames[now.month - 1];

    final dates = lateRecordsThisMonth
        .map((r) => _parse(r['date']))
        .whereType<DateTime>()
        .toList()
      ..sort((a, b) => b.compareTo(a));

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.dangerLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.danger.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Late Coming in $monthLabel (12:00 AM – 5:00 AM): ${dates.length} '
                  '${dates.length == 1 ? 'time' : 'times'}',
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in dates)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.danger.withOpacity(0.3)),
                  ),
                  child: Text(
                    _shortDate(d),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.danger,
                    ),
                  ),
                ),
            ],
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
      itemBuilder: (context, index) => _buildRecordCard(list[index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('In/Out Hostel'),
          bottom: const TabBar(
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'Today'),
              Tab(text: 'This Week'),
              Tab(text: 'History'),
            ],
          ),
        ),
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
                  message: 'No flap gate records available',
                  icon: Icons.door_sliding_outlined,
                );
              }

              final records = snapshot.data!;
              // The monthly late-coming tally is a personal summary — it
              // would be meaningless summed across every student.
              final lateThisMonth = _isAdmin
                  ? <dynamic>[]
                  : records.where((r) => _isLateComing(r) && _isThisMonth(r)).toList();
              return Column(
                children: [
                  _buildLateComingBanner(lateThisMonth),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _buildTabBody(records, 'today', 'No in/out swipes recorded today',
                            Icons.today_outlined),
                        _buildTabBody(records, 'week', 'No swipes recorded this week',
                            Icons.calendar_view_week_outlined),
                        _buildTabBody(records, 'history', 'No older records found',
                            Icons.history_outlined),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
