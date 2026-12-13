import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Student food feedback for the mess, backed by the Odoo module
/// `rvg_mess_menu` (model `rvg.mess.feedback`: date, meal, student, 1-5
/// rating, aspects, comment).
///
/// [MessFeedbackStudent] is the student's rating form; [MessFeedbackAdmin]
/// is the manager's analytics view.

const String _model = 'rvg.mess.feedback';
final DateFormat _isoDate = DateFormat('yyyy-MM-dd');

const List<String> _aspectOptions = [
  'Overall',
  'Taste',
  'Quantity',
  'Quality',
  'Hygiene',
  'Variety',
  'Service',
];

const List<String> _ratingWords = ['', 'Poor', 'Fair', 'Good', 'Very good', 'Excellent'];

Color _ratingColor(num r) {
  if (r >= 4) return AppColors.success;
  if (r >= 3) return AppColors.warning;
  return AppColors.danger;
}

int _mealOrder(String meal) {
  final m = meal.toLowerCase();
  if (m.contains('break')) return 0;
  if (m.contains('lunch')) return 1;
  if (m.contains('dinner')) return 2;
  return 3;
}

IconData _mealIcon(String meal) {
  final m = meal.toLowerCase();
  if (m.contains('break')) return Icons.free_breakfast_outlined;
  if (m.contains('dinner')) return Icons.nightlight_outlined;
  if (m.contains('lunch')) return Icons.wb_sunny_outlined;
  return Icons.restaurant_outlined;
}

/// The meal slots (LUNCH / DINNER / BREAKFAST), or every active product
/// when none are named that way.
Future<List<Map<String, dynamic>>> _loadMeals(OdooClient client) async {
  final products = await client.callKw({
    'model': 'lunch.product',
    'method': 'search_read',
    'args': [],
    'kwargs': {
      'domain': [
        ['active', '=', true]
      ],
      'fields': ['name'],
      'order': 'name',
    },
  });
  var meals = List<Map<String, dynamic>>.from(
      (products as List).map((e) => Map<String, dynamic>.from(e as Map)));
  final slots = meals.where((p) {
    final n = odooText(p['name']).toLowerCase();
    return n.contains('lunch') || n.contains('dinner') || n.contains('break');
  }).toList();
  if (slots.isNotEmpty) meals = slots;
  meals.sort((a, b) => _mealOrder(odooText(a['name'])).compareTo(_mealOrder(odooText(b['name']))));
  return meals;
}

/// A row of 5 stars for a (possibly fractional) average.
class StarsDisplay extends StatelessWidget {
  final double value;
  final double size;

  const StarsDisplay({Key? key, required this.value, this.size = 18}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 5; i++)
          Icon(
            value >= i + 0.75
                ? Icons.star_rounded
                : (value > i + 0.25 ? Icons.star_half_rounded : Icons.star_outline_rounded),
            size: size,
            color: AppColors.accentGold,
          ),
      ],
    );
  }
}

// =====================================================================
// Student: give feedback
// =====================================================================

class _Draft {
  int rating = 0;
  final Set<String> aspects = {};
  final TextEditingController comment = TextEditingController();
  int? existingId;

  void dispose() => comment.dispose();
}

class _StudentData {
  final List<Map<String, dynamic>> meals;
  final List<Map<String, dynamic>> mine; // my feedback, last 3 days

  const _StudentData(this.meals, this.mine);
}

class MessFeedbackStudent extends StatefulWidget {
  final OdooClient client;

  const MessFeedbackStudent({Key? key, required this.client}) : super(key: key);

  @override
  State<MessFeedbackStudent> createState() => _MessFeedbackStudentState();
}

class _MessFeedbackStudentState extends State<MessFeedbackStudent> {
  late Future<_StudentData> _future;
  late DateTime _day;
  final Map<int, _Draft> _drafts = {};
  final Set<int> _submitting = {};
  String? _draftsFor; // "date" the drafts were built for

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _day = DateTime(now.year, now.month, now.day);
    _future = _load();
  }

  @override
  void dispose() {
    for (final d in _drafts.values) {
      d.dispose();
    }
    super.dispose();
  }

  Future<_StudentData> _load() async {
    final meals = await _loadMeals(widget.client);
    final since = DateTime.now().subtract(const Duration(days: 2));
    final rows = await widget.client.callKw({
      'model': _model,
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['user_id', '=', widget.client.sessionId?.userId],
          ['date', '>=', _isoDate.format(since)],
        ],
        'fields': ['date', 'product_id', 'rating', 'aspects', 'comment'],
        'order': 'date desc',
        'limit': 50,
      },
    });
    final mine = List<Map<String, dynamic>>.from(
        (rows as List).map((e) => Map<String, dynamic>.from(e as Map)));
    _draftsFor = null; // rebuild drafts from the fresh data
    return _StudentData(meals, mine);
  }

  void _reload() => setState(() => _future = _load());

  /// (Re)builds one draft per meal for the selected day, pre-filled from
  /// any feedback already given.
  void _ensureDrafts(_StudentData data) {
    final key = _isoDate.format(_day);
    if (_draftsFor == key) return;
    for (final d in _drafts.values) {
      d.dispose();
    }
    _drafts.clear();
    for (final meal in data.meals) {
      final id = meal['id'] as int;
      final d = _Draft();
      for (final f in data.mine) {
        if (odooId(f['product_id']) == id && odooText(f['date']) == key) {
          d.existingId = f['id'] as int;
          d.rating = (f['rating'] as num?)?.toInt() ?? 0;
          d.comment.text = odooText(f['comment']);
          d.aspects.addAll(odooText(f['aspects'])
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty));
        }
      }
      _drafts[id] = d;
    }
    _draftsFor = key;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit(Map<String, dynamic> meal) async {
    final id = meal['id'] as int;
    final d = _drafts[id]!;
    if (d.rating < 1) {
      _snack('Tap the stars to rate ${odooText(meal['name'])}.');
      return;
    }
    setState(() => _submitting.add(id));
    try {
      final vals = {
        'rating': d.rating,
        'aspects': d.aspects.join(', '),
        'comment': d.comment.text.trim(),
      };
      if (d.existingId != null) {
        await widget.client.callKw({
          'model': _model,
          'method': 'write',
          'args': [
            [d.existingId],
            vals,
          ],
          'kwargs': {},
        });
      } else {
        await widget.client.callKw({
          'model': _model,
          'method': 'create',
          'args': [
            {
              ...vals,
              'date': _isoDate.format(_day),
              'product_id': id,
              'user_id': widget.client.sessionId?.userId,
            }
          ],
          'kwargs': {},
        });
      }
      _snack('Thanks! Your feedback on ${odooText(meal['name'])} was saved.');
      _reload();
    } catch (e) {
      _snack('Could not save feedback: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _submitting.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_StudentData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading...');
        }
        if (snap.hasError) {
          return ErrorView(
            message: 'Food feedback is not available yet. Ask the mess manager to install '
                '"RVG Mess Daily Menu & Feedback" in Odoo.\n\n${friendlyError(snap.error)}',
          );
        }
        final data = snap.data!;
        _ensureDrafts(data);

        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final days = [today, today.subtract(const Duration(days: 1))];

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            const Text('How was the food?',
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
            const SizedBox(height: 2),
            const Text('Your feedback helps the mess improve. Only the mess team can read it.',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final d in days)
                  AppFilterChip(
                    label: d == today
                        ? 'Today'
                        : 'Previous day (${DateFormat('d MMM').format(d)})',
                    selected: d == _day,
                    onTap: () => setState(() {
                      _day = d;
                      _draftsFor = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (data.meals.isEmpty)
              const EmptyState(message: 'No meals to rate.', icon: Icons.restaurant_outlined)
            else
              for (final meal in data.meals) _mealForm(meal),
          ],
        );
      },
    );
  }

  Widget _mealForm(Map<String, dynamic> meal) {
    final id = meal['id'] as int;
    final name = odooText(meal['name']);
    final d = _drafts[id]!;
    final saving = _submitting.contains(id);

    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_mealIcon(name), size: 20, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Expanded(
                child: Text(name,
                    style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textPrimary)),
              ),
              if (d.existingId != null)
                const StatusPill(label: 'Submitted', color: AppColors.success),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 1; i <= 5; i++)
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: saving ? null : () => setState(() => d.rating = i),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      i <= d.rating ? Icons.star_rounded : Icons.star_outline_rounded,
                      size: 38,
                      color: i <= d.rating ? AppColors.accentGold : AppColors.divider,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              if (d.rating > 0)
                Text(_ratingWords[d.rating],
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: _ratingColor(d.rating))),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            children: [
              for (final a in _aspectOptions)
                Padding(
                  padding: const EdgeInsets.only(right: 6, bottom: 6),
                  child: FilterChip(
                    label: Text(a, style: const TextStyle(fontSize: 12)),
                    selected: d.aspects.contains(a),
                    visualDensity: VisualDensity.compact,
                    onSelected: saving
                        ? null
                        : (v) => setState(() {
                              if (v) {
                                d.aspects.add(a);
                              } else {
                                d.aspects.remove(a);
                              }
                            }),
                  ),
                ),
            ],
          ),
          TextField(
            controller: d.comment,
            enabled: !saving,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'Anything to add? (optional)',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: saving ? null : () => _submit(meal),
              icon: saving
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.send_outlined, size: 18),
              label: Text(d.existingId != null ? 'Update feedback' : 'Submit feedback'),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
// Manager: analytics
// =====================================================================

class _AdminData {
  final List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> meals;
  final Map<int, String> codes; // res.users id -> student code

  const _AdminData(this.rows, this.meals, this.codes);
}

class MessFeedbackAdmin extends StatefulWidget {
  final OdooClient client;

  const MessFeedbackAdmin({Key? key, required this.client}) : super(key: key);

  @override
  State<MessFeedbackAdmin> createState() => _MessFeedbackAdminState();
}

class _MessFeedbackAdminState extends State<MessFeedbackAdmin> {
  int _days = 7; // 1 = today, 0 = previous day only, 7, 30
  int? _mealId;
  late Future<_AdminData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  void _setDays(int d) {
    if (d == _days) return;
    setState(() {
      _days = d;
      _future = _load();
    });
  }

  Future<_AdminData> _load() async {
    final now = DateTime.now();
    final List<dynamic> domain;
    if (_days == 0) {
      // Previous day only.
      domain = [
        ['date', '=', _isoDate.format(now.subtract(const Duration(days: 1)))],
      ];
    } else {
      domain = [
        ['date', '>=', _isoDate.format(now.subtract(Duration(days: _days - 1)))],
      ];
    }
    final meals = await _loadMeals(widget.client);
    final rows = await widget.client.callKw({
      'model': _model,
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': domain,
        'fields': ['date', 'product_id', 'user_id', 'rating', 'aspects', 'comment'],
        'order': 'date desc, id desc',
        'limit': 3000,
      },
    });
    final list = List<Map<String, dynamic>>.from(
        (rows as List).map((e) => Map<String, dynamic>.from(e as Map)));

    // Student codes are a nicety — never let a failure here hide the data.
    final codes = <int, String>{};
    try {
      final ids = list.map((r) => odooId(r['user_id'])).whereType<int>().toSet().toList();
      if (ids.isNotEmpty) {
        final students = await widget.client.callKw({
          'model': 'student.student',
          'method': 'search_read',
          'args': [],
          'kwargs': {
            'domain': [
              ['user_id', 'in', ids]
            ],
            'fields': ['user_id', 'student_code'],
            'limit': 3000,
          },
        });
        for (final s in students as List) {
          final uid = odooId(s['user_id']);
          if (uid != null) codes[uid] = odooText(s['student_code']);
        }
      }
    } catch (_) {}
    return _AdminData(list, meals, codes);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_AdminData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return Column(children: [_filters(const []), const Expanded(child: LoadingView())]);
        }
        if (snap.hasError) {
          return ErrorView(
            message: 'Food feedback is not available on the server. Install '
                '"RVG Mess Daily Menu & Feedback" in Odoo first.\n\n${friendlyError(snap.error)}',
          );
        }
        final data = snap.data!;
        final rows = _mealId == null
            ? data.rows
            : data.rows.where((r) => odooId(r['product_id']) == _mealId).toList();

        return Column(
          children: [
            _filters(data.meals),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  setState(() => _future = _load());
                  await _future;
                },
                child: rows.isEmpty
                    ? ListView(children: const [
                        SizedBox(height: 80),
                        EmptyState(
                            message: 'No feedback in this period yet.',
                            icon: Icons.rate_review_outlined),
                      ])
                    : _analytics(rows, data),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _filters(List<Map<String, dynamic>> meals) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final p in const [
              [1, 'Today'],
              [0, 'Previous day'],
              [7, '7 days'],
              [30, '30 days'],
            ])
              AppFilterChip(
                label: p[1] as String,
                selected: _days == p[0],
                onTap: () => _setDays(p[0] as int),
              ),
            const SizedBox(width: 10),
            if (meals.length > 1) ...[
              AppFilterChip(
                label: 'All meals',
                selected: _mealId == null,
                color: AppColors.primaryDark,
                onTap: () => setState(() => _mealId = null),
              ),
              for (final m in meals)
                AppFilterChip(
                  label: odooText(m['name']),
                  selected: _mealId == m['id'],
                  color: AppColors.primaryDark,
                  onTap: () => setState(() => _mealId = m['id'] as int),
                ),
            ],
          ],
        ),
      ),
    );
  }

  BoxDecoration get _card => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: AppColors.primary.withOpacity(0.10),
              blurRadius: 14,
              offset: const Offset(0, 6)),
        ],
      );

  Widget _title(IconData icon, String text) => Row(
        children: [
          Icon(icon, size: 18, color: AppColors.primaryDark),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          ),
        ],
      );

  Widget _analytics(List<Map<String, dynamic>> rows, _AdminData data) {
    int ratingOf(Map<String, dynamic> r) => (r['rating'] as num?)?.toInt() ?? 0;

    final count = rows.length;
    final avg = rows.fold<int>(0, (s, r) => s + ratingOf(r)) / count;
    final dist = List<int>.filled(5, 0);
    for (final r in rows) {
      final v = ratingOf(r);
      if (v >= 1 && v <= 5) dist[v - 1]++;
    }
    final positive = (dist[3] + dist[4]) / count;
    final low = dist[0] + dist[1];

    // Per meal
    final mealSum = <String, int>{};
    final mealCnt = <String, int>{};
    for (final r in rows) {
      final m = odooText(r['product_id'], fallback: 'Meal');
      mealSum[m] = (mealSum[m] ?? 0) + ratingOf(r);
      mealCnt[m] = (mealCnt[m] ?? 0) + 1;
    }
    final mealNames = mealSum.keys.toList()
      ..sort((a, b) => _mealOrder(a).compareTo(_mealOrder(b)));

    // Per day
    final daySum = <String, int>{};
    final dayCnt = <String, int>{};
    for (final r in rows) {
      final d = odooText(r['date']);
      daySum[d] = (daySum[d] ?? 0) + ratingOf(r);
      dayCnt[d] = (dayCnt[d] ?? 0) + 1;
    }
    final dayKeys = daySum.keys.toList()..sort();

    // Aspects, most mentioned first
    final aspectCount = <String, int>{};
    for (final r in rows) {
      for (final a in odooText(r['aspects']).split(',')) {
        final t = a.trim();
        if (t.isNotEmpty) aspectCount[t] = (aspectCount[t] ?? 0) + 1;
      }
    }
    final aspects = aspectCount.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final withComment = rows.where((r) => odooText(r['comment']).isNotEmpty).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
      children: [
        // ---- headline ---------------------------------------------------
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [Color(0xFFF59E0B), Color(0xFFB45309)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                  color: const Color(0xFFB45309).withOpacity(0.35),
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
                    const Text('Average rating',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white70)),
                    const SizedBox(height: 4),
                    Text(avg.toStringAsFixed(1),
                        style: const TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            height: 1)),
                    const SizedBox(height: 6),
                    StarsDisplay(value: avg, size: 22),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$count',
                      style: const TextStyle(
                          fontSize: 26, fontWeight: FontWeight.w900, color: Colors.white)),
                  const Text('responses',
                      style: TextStyle(fontSize: 12, color: Colors.white70)),
                  const SizedBox(height: 8),
                  Text('${(positive * 100).round()}% happy (4-5★)',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                  Text('$low low (1-2★)',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ---- distribution -------------------------------------------------
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(Icons.bar_chart_outlined, 'Ratings given'),
              const SizedBox(height: 14),
              SizedBox(
                height: 170,
                child: BarChart(
                  BarChartData(
                    alignment: BarChartAlignment.spaceAround,
                    maxY: math.max(1, dist.reduce(math.max)) * 1.25,
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    barTouchData: BarTouchData(enabled: true),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 30,
                          getTitlesWidget: (value, meta) => Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text('${value.toInt() + 1}★',
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textSecondary)),
                          ),
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < 5; i++)
                        BarChartGroupData(
                          x: i,
                          showingTooltipIndicators: dist[i] > 0 ? [0] : [],
                          barRods: [
                            BarChartRodData(
                              toY: dist[i].toDouble(),
                              width: 30,
                              color: _ratingColor(i + 1),
                              borderRadius:
                                  const BorderRadius.vertical(top: Radius.circular(8)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ---- per meal -------------------------------------------------------
        if (mealNames.length > 1) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title(Icons.restaurant_outlined, 'By meal'),
                const SizedBox(height: 10),
                for (final m in mealNames)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(m,
                                  style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.textPrimary)),
                            ),
                            Text(
                                '${(mealSum[m]! / mealCnt[m]!).toStringAsFixed(1)}★  ·  ${mealCnt[m]}',
                                style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textSecondary)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: (mealSum[m]! / mealCnt[m]!) / 5,
                            minHeight: 10,
                            backgroundColor: AppColors.divider,
                            valueColor:
                                AlwaysStoppedAnimation(_ratingColor(mealSum[m]! / mealCnt[m]!)),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // ---- trend ------------------------------------------------------------
        if (dayKeys.length > 1) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title(Icons.show_chart, 'Daily average'),
                const SizedBox(height: 16),
                SizedBox(
                  height: 170,
                  child: LineChart(
                    LineChartData(
                      minY: 0,
                      maxY: 5,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: 1,
                        getDrawingHorizontalLine: (_) =>
                            FlLine(color: AppColors.divider, strokeWidth: 1),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 24,
                            interval: 1,
                            getTitlesWidget: (v, meta) => Text(v.toInt().toString(),
                                style: const TextStyle(
                                    fontSize: 10, color: AppColors.textSecondary)),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 26,
                            interval: 1,
                            getTitlesWidget: (v, meta) {
                              final i = v.toInt();
                              if (i < 0 || i >= dayKeys.length) return const SizedBox.shrink();
                              final step = (dayKeys.length / 5).ceil();
                              if (i % step != 0 && i != dayKeys.length - 1) {
                                return const SizedBox.shrink();
                              }
                              final d = DateTime.tryParse(dayKeys[i]);
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(d == null ? '' : DateFormat('d MMM').format(d),
                                    style: const TextStyle(
                                        fontSize: 9.5, color: AppColors.textSecondary)),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: [
                            for (var i = 0; i < dayKeys.length; i++)
                              FlSpot(i.toDouble(), daySum[dayKeys[i]]! / dayCnt[dayKeys[i]]!),
                          ],
                          isCurved: true,
                          color: AppColors.accentGold,
                          barWidth: 3.5,
                          isStrokeCapRound: true,
                          dotData: FlDotData(
                            show: true,
                            getDotPainter: (s, p, b, i) => FlDotCirclePainter(
                                radius: 4,
                                color: Colors.white,
                                strokeWidth: 2.5,
                                strokeColor: AppColors.accentGold),
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              colors: [
                                AppColors.accentGold.withOpacity(0.30),
                                AppColors.accentGold.withOpacity(0)
                              ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // ---- aspects --------------------------------------------------------------
        if (aspects.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title(Icons.label_outline, 'Most mentioned'),
                const SizedBox(height: 10),
                Wrap(
                  children: [
                    for (final a in aspects)
                      AppTag(
                          label: '${a.key} · ${a.value}',
                          icon: Icons.tag,
                          color: AppColors.info),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // ---- comments ------------------------------------------------------------------
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(Icons.chat_bubble_outline, 'Comments (${withComment.length})'),
              const SizedBox(height: 6),
              if (withComment.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No written comments in this period.',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                ),
              for (final r in withComment.take(40)) _commentTile(r, data),
            ],
          ),
        ),
      ],
    );
  }

  Widget _commentTile(Map<String, dynamic> r, _AdminData data) {
    final rating = (r['rating'] as num?)?.toInt() ?? 0;
    final uid = odooId(r['user_id']);
    final name = odooText(r['user_id'], fallback: 'Student');
    final code = uid == null ? '' : (data.codes[uid] ?? '');
    final d = DateTime.tryParse(odooText(r['date']));

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _ratingColor(rating).withOpacity(0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: _ratingColor(rating), width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StarsDisplay(value: rating.toDouble(), size: 15),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${odooText(r['product_id'])}'
                  '${d == null ? '' : ' · ${DateFormat('d MMM').format(d)}'}',
                  style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(odooText(r['comment']),
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text(code.isEmpty ? name : '$name ($code)',
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}
