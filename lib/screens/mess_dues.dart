import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Mess Admin > Dues — students whose mess wallet is below zero.
///
/// A wallet balance is the sum of that student's `lunch.cashmove` rows
/// (credits positive, meal payments negative), the same figure the Students
/// tab shows. A negative balance is money the student owes the mess.
/// "Low balance" lists students still above zero but close to running out.
class MessDuesReport extends StatefulWidget {
  final OdooClient client;

  const MessDuesReport({Key? key, required this.client}) : super(key: key);

  @override
  State<MessDuesReport> createState() => _MessDuesReportState();
}

class _DueRow {
  final int userId;
  final String name;
  final String code;
  final String mobile;
  final String hostel;
  final String room;
  final String gender;
  final double balance;

  const _DueRow({
    required this.userId,
    required this.name,
    required this.code,
    required this.mobile,
    required this.hostel,
    required this.room,
    required this.gender,
    required this.balance,
  });
}

class _MessDuesReportState extends State<MessDuesReport> {
  static const double _lowBalanceLimit = 100;

  late Future<List<_DueRow>> _future;
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _mode = 'dues'; // dues | low
  String _minDue = 'any'; // any | 500 | 1000
  String _sort = 'amount'; // amount | name
  String _gender = 'all';

  @override
  void initState() {
    super.initState();
    _future = _load();
    _search.addListener(() => setState(() => _query = _search.text.trim().toLowerCase()));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _future = _load());

  Future<List<_DueRow>> _load() async {
    // One query: total of every student's wallet movements.
    final groups = await widget.client.callKw({
      'model': 'lunch.cashmove',
      'method': 'read_group',
      'args': [],
      'kwargs': {
        'domain': [],
        'fields': ['amount:sum'],
        'groupby': ['user_id'],
        'lazy': false,
      },
    });

    final balances = <int, double>{};
    final names = <int, String>{};
    for (final g in groups as List) {
      final uid = odooId(g['user_id']);
      if (uid == null) continue;
      final raw = g['amount'] ?? g['amount_sum'] ?? 0;
      balances[uid] = (raw as num).toDouble();
      names[uid] = odooText(g['user_id']);
    }

    // Only the people we will actually list need student details.
    final wanted = balances.entries
        .where((e) => e.value < _lowBalanceLimit)
        .map((e) => e.key)
        .toList();

    final info = <int, Map<String, dynamic>>{};
    for (var i = 0; i < wanted.length; i += 400) {
      final chunk = wanted.sublist(i, (i + 400).clamp(0, wanted.length));
      try {
        final students = await widget.client.callKw({
          'model': 'student.student',
          'method': 'search_read',
          'args': [],
          'kwargs': {
            'domain': [
              ['user_id', 'in', chunk]
            ],
            'fields': [
              'user_id',
              'student_name',
              'student_code',
              'student_mobile_no',
              'hostel_name',
              'room_no',
              'gender',
            ],
            'limit': 1000,
          },
        });
        for (final s in students as List) {
          final uid = odooId(s['user_id']);
          if (uid != null) info[uid] = Map<String, dynamic>.from(s as Map);
        }
      } catch (e) {
        // Details are a nicety — the balances themselves must still show.
        print('Dues: student details failed: $e');
      }
    }

    return [
      for (final uid in wanted)
        _DueRow(
          userId: uid,
          name: odooText(info[uid]?['student_name'], fallback: names[uid] ?? 'User $uid'),
          code: odooText(info[uid]?['student_code']),
          mobile: odooText(info[uid]?['student_mobile_no']),
          hostel: odooText(info[uid]?['hostel_name']),
          room: odooText(info[uid]?['room_no']),
          gender: odooText(info[uid]?['gender']),
          balance: balances[uid]!,
        ),
    ];
  }

  String _genderKey(String g) {
    final v = g.toLowerCase();
    if (v.isEmpty) return 'other';
    if (v.startsWith('f')) return 'female';
    if (v.startsWith('m')) return 'male';
    return 'other';
  }

  String _money(double v) => '₹${NumberFormat('#,##0.00').format(v.abs())}';

  List<_DueRow> _filtered(List<_DueRow> all) {
    final minDue = _minDue == 'any' ? 0 : double.parse(_minDue);
    final list = all.where((r) {
      if (_mode == 'dues') {
        if (r.balance >= -0.005) return false;
        if (-r.balance < minDue) return false;
      } else {
        if (r.balance < -0.005 || r.balance >= _lowBalanceLimit) return false;
      }
      if (_gender != 'all' && _genderKey(r.gender) != _gender) return false;
      if (_query.isEmpty) return true;
      return r.name.toLowerCase().contains(_query) ||
          r.code.toLowerCase().contains(_query) ||
          r.mobile.toLowerCase().contains(_query) ||
          r.hostel.toLowerCase().contains(_query);
    }).toList();

    if (_sort == 'name') {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } else {
      list.sort((a, b) => a.balance.compareTo(b.balance)); // most owed first
    }
    return list;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _call(String number) async {
    final ok = await launchUrl(Uri(scheme: 'tel', path: number));
    if (!ok) _snack('Could not open the dialer. Call $number directly.');
  }

  Future<void> _copyList(List<_DueRow> rows) async {
    final buf = StringBuffer(_mode == 'dues' ? 'Mess dues\n' : 'Mess low balance\n');
    for (final r in rows) {
      buf.writeln('${r.name}${r.code.isEmpty ? '' : ' (${r.code})'}'
          '${r.mobile.isEmpty ? '' : ' - ${r.mobile}'}'
          ' - ${r.balance < 0 ? 'owes ' : 'balance '}${_money(r.balance)}');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    _snack('Copied ${rows.length} students to the clipboard.');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<_DueRow>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Calculating dues...');
        }
        if (snap.hasError) {
          return ErrorView(message: 'Error: ${friendlyError(snap.error)}');
        }
        final all = snap.data!;
        final rows = _filtered(all);
        final total = rows.fold<double>(0, (s, r) => s + r.balance);
        final dueAll = all.where((r) => r.balance < -0.005).toList();
        final dueTotal = dueAll.fold<double>(0, (s, r) => s + r.balance);

        return RefreshIndicator(
          onRefresh: () async {
            _reload();
            await _future;
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              // ---- headline ----
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Color(0xFFEF4444), Color(0xFF991B1B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                        color: const Color(0xFF991B1B).withOpacity(0.35),
                        blurRadius: 18,
                        offset: const Offset(0, 10)),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Total dues',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white70)),
                          const SizedBox(height: 4),
                          Text(_money(dueTotal),
                              style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  height: 1)),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('${dueAll.length}',
                            style: const TextStyle(
                                fontSize: 26, fontWeight: FontWeight.w900, color: Colors.white)),
                        const Text('students owe',
                            style: TextStyle(fontSize: 12, color: Colors.white70)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // ---- filters ----
              TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: 'Search name, code, mobile or hostel',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close, size: 18), onPressed: _search.clear)
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    AppFilterChip(
                      label: 'Dues',
                      selected: _mode == 'dues',
                      color: AppColors.danger,
                      onTap: () => setState(() => _mode = 'dues'),
                    ),
                    AppFilterChip(
                      label: 'Low balance (< ₹${_lowBalanceLimit.round()})',
                      selected: _mode == 'low',
                      color: AppColors.warning,
                      onTap: () => setState(() => _mode = 'low'),
                    ),
                    const SizedBox(width: 8),
                    for (final g in const [
                      ['all', 'All'],
                      ['male', 'Boys'],
                      ['female', 'Girls'],
                    ])
                      AppFilterChip(
                        label: g[1],
                        selected: _gender == g[0],
                        onTap: () => setState(() => _gender = g[0]),
                      ),
                  ],
                ),
              ),
              if (_mode == 'dues')
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final m in const [
                        ['any', 'Any amount'],
                        ['500', '₹500 or more'],
                        ['1000', '₹1,000 or more'],
                      ])
                        AppFilterChip(
                          label: m[1],
                          selected: _minDue == m[0],
                          color: AppColors.primaryDark,
                          onTap: () => setState(() => _minDue = m[0]),
                        ),
                      const SizedBox(width: 8),
                      AppFilterChip(
                        label: 'Highest first',
                        selected: _sort == 'amount',
                        color: AppColors.primaryDark,
                        onTap: () => setState(() => _sort = 'amount'),
                      ),
                      AppFilterChip(
                        label: 'A–Z',
                        selected: _sort == 'name',
                        color: AppColors.primaryDark,
                        onTap: () => setState(() => _sort = 'name'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${rows.length} student${rows.length == 1 ? '' : 's'}'
                      '${_mode == 'dues' ? ' · ${_money(total)} due' : ''}',
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textSecondary),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: rows.isEmpty ? null : () => _copyList(rows),
                    icon: const Icon(Icons.copy_all_outlined, size: 16),
                    label: const Text('Copy list'),
                  ),
                ],
              ),

              // ---- list ----
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: EmptyState(
                    message: _mode == 'dues'
                        ? 'No students owe money right now.'
                        : 'No students with a low balance.',
                    icon: Icons.verified_outlined,
                  ),
                )
              else
                for (final r in rows) _rowCard(r),
            ],
          ),
        );
      },
    );
  }

  Widget _rowCard(_DueRow r) {
    final owes = r.balance < 0;
    final color = owes ? AppColors.danger : AppColors.warning;
    final where = [
      if (r.hostel.isNotEmpty) r.hostel,
      if (r.room.isNotEmpty) 'Room ${r.room}',
    ].join(' · ');

    return AppCard(
      margin: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                if (r.code.isNotEmpty)
                  Text('Code: ${r.code}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                if (where.isNotEmpty)
                  Text(where,
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                if (r.mobile.isNotEmpty)
                  InkWell(
                    onTap: () => _call(r.mobile),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.phone_outlined, size: 14, color: AppColors.primaryDark),
                          const SizedBox(width: 4),
                          Text(r.mobile,
                              style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryDark)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_money(r.balance),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
              Text(owes ? 'owes' : 'left',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
            ],
          ),
        ],
      ),
    );
  }
}
