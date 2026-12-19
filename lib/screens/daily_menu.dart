import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/weekly_menu_editor.dart';
import 'package:untitled/services/mess_menu_presets.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Day-wise mess menu, backed by the Odoo module `rvg_mess_menu`
/// (model `rvg.mess.menu`: date, meal, dishes, special).
///
/// [DailyMenuCard] is what students see; [DailyMenuAdmin] is the manager's
/// editor. Both treat a missing model as "feature not installed" rather
/// than an error.

const String _model = 'rvg.mess.menu';
final DateFormat _isoDate = DateFormat('yyyy-MM-dd');

/// Meal key (as stored in Odoo) -> display label, in serving order.
const List<List<String>> _meals = [
  ['breakfast', 'Breakfast'],
  ['lunch', 'Lunch / Tiffin'],
  ['dinner', 'Dinner'],
];

const Map<String, String> _mealTimes = {
  'breakfast': '8:00 AM – 11:00 AM',
  'lunch': '12:30 PM – 2:30 PM',
  'dinner': '8:00 PM – 10:30 PM',
};

const String _menuFootnote =
    'Salad, onion and achar are provided with lunch and dinner. Dahi, Chaas, Namkeen, '
    'Papad & Sprouts, and Milk, Tea/Coffee, Bread, Jam, Butter & Fruit Plate at breakfast, '
    'are on payment basis. Jain food is available on request.';

String _mealLabel(String key) {
  for (final m in _meals) {
    if (m[0] == key) return m[1];
  }
  return key;
}

int _mealOrder(String key) {
  final i = _meals.indexWhere((m) => m[0] == key);
  return i < 0 ? 99 : i;
}

IconData _mealIcon(String key) {
  switch (key) {
    case 'breakfast':
      return Icons.free_breakfast_outlined;
    case 'dinner':
      return Icons.nightlight_outlined;
    default:
      return Icons.wb_sunny_outlined;
  }
}

Color _mealColor(String key) {
  switch (key) {
    case 'breakfast':
      return const Color(0xFFF59E0B);
    case 'dinner':
      return const Color(0xFF2B5278);
    default:
      return const Color(0xFF10B981);
  }
}

/// Dishes as a clean list: one per non-empty line (commas also split).
List<String> dishList(String items) {
  return items
      .split(RegExp(r'[\n,]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

// =====================================================================
// Student view
// =====================================================================

class DailyMenuCard extends StatefulWidget {
  final OdooClient client;

  const DailyMenuCard({Key? key, required this.client}) : super(key: key);

  @override
  State<DailyMenuCard> createState() => _DailyMenuCardState();
}

class _DailyMenuCardState extends State<DailyMenuCard> {
  late Future<List<Map<String, dynamic>>?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  /// Menus for today and the next 6 days; null when the module is missing.
  Future<List<Map<String, dynamic>>?> _load() async {
    final today = DateTime.now();
    final end = today.add(const Duration(days: 6));
    try {
      final rows = await widget.client.callKw({
        'model': _model,
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['date', '>=', _isoDate.format(today)],
            ['date', '<=', _isoDate.format(end)],
          ],
          'fields': ['date', 'meal', 'items', 'special'],
          'order': 'date',
          'limit': 100,
        },
      });
      return List<Map<String, dynamic>>.from(
          (rows as List).map((e) => Map<String, dynamic>.from(e as Map)));
    } catch (e) {
      print('Daily menu unavailable: $e');
      return null;
    }
  }

  Widget _mealBlock(Map<String, dynamic> m, {bool compact = false}) {
    final key = odooText(m['meal']);
    final color = _mealColor(key);
    final dishes = dishList(odooText(m['items']));
    final special = odooText(m['special']);
    final time = _mealTimes[key];

    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: compact ? 8 : 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_mealIcon(key), size: 18, color: color),
              const SizedBox(width: 8),
              Text(_mealLabel(key),
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: color)),
              const Spacer(),
              if (time != null)
                Text(time,
                    style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in dishes)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: color.withOpacity(0.30)),
                  ),
                  child: Text(d,
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary)),
                ),
            ],
          ),
          if (special.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.star_rounded, size: 16, color: AppColors.accentGold),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(special,
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>?>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const SizedBox(
              height: 90, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        final all = snap.data;
        if (all == null) return const SizedBox.shrink(); // module not installed

        final todayKey = _isoDate.format(DateTime.now());
        final byDate = <String, List<Map<String, dynamic>>>{};
        for (final m in all) {
          byDate.putIfAbsent(odooText(m['date']), () => []).add(m);
        }
        for (final list in byDate.values) {
          list.sort((a, b) =>
              _mealOrder(odooText(a['meal'])).compareTo(_mealOrder(odooText(b['meal']))));
        }
        final today = byDate[todayKey] ?? [];
        final upcomingKeys = byDate.keys.where((k) => k != todayKey).toList()..sort();

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                  color: AppColors.primary.withOpacity(0.10),
                  blurRadius: 14,
                  offset: const Offset(0, 6)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.menu_book_outlined, size: 20, color: AppColors.primaryDark),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text("Today's Menu",
                        style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                            color: AppColors.textPrimary)),
                  ),
                  Text(DateFormat('EEE, d MMM').format(DateTime.now()),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                ],
              ),
              const SizedBox(height: 10),
              if (today.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text("Today's menu has not been published yet.",
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                )
              else
                for (final m in today) _mealBlock(m),
              if (upcomingKeys.isNotEmpty)
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.zero,
                    title: const Text('Coming days',
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryDark)),
                    children: [
                      for (final key in upcomingKeys) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              DateFormat('EEEE, d MMM').format(DateTime.parse(key)),
                              style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textSecondary),
                            ),
                          ),
                        ),
                        for (final m in byDate[key]!) _mealBlock(m, compact: true),
                      ],
                    ],
                  ),
                ),
              const Divider(height: 18),
              const Text(_menuFootnote,
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.35)),
            ],
          ),
        );
      },
    );
  }
}

// =====================================================================
// Manager editor
// =====================================================================

class DailyMenuAdmin extends StatefulWidget {
  final OdooClient client;

  const DailyMenuAdmin({Key? key, required this.client}) : super(key: key);

  @override
  State<DailyMenuAdmin> createState() => _DailyMenuAdminState();
}

class _DailyMenuAdminState extends State<DailyMenuAdmin> {
  static const int _daysAhead = 21;

  /// date -> meal key -> row
  late Future<Map<String, Map<String, Map<String, dynamic>>>> _future;
  late DateTime _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selected = DateTime(now.year, now.month, now.day);
    _future = _load();
  }

  void _reload() => setState(() => _future = _load());

  Future<Map<String, Map<String, Map<String, dynamic>>>> _load() async {
    final start = DateTime.now().subtract(const Duration(days: 1));
    final end = DateTime.now().add(const Duration(days: _daysAhead));
    final rows = await widget.client.callKw({
      'model': _model,
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['date', '>=', _isoDate.format(start)],
          ['date', '<=', _isoDate.format(end)],
        ],
        'fields': ['date', 'meal', 'items', 'special'],
        'limit': 500,
      },
    });
    final menus = <String, Map<String, Map<String, dynamic>>>{};
    for (final r in rows as List) {
      final row = Map<String, dynamic>.from(r as Map);
      menus.putIfAbsent(odooText(row['date']), () => {})[odooText(row['meal'])] = row;
    }
    return menus;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _edit(String mealKey, Map<String, dynamic>? existing) async {
    final items = TextEditingController(text: odooText(existing?['items']));
    final special = TextEditingController(text: odooText(existing?['special']));

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('${_mealLabel(mealKey)} · ${DateFormat('EEE, d MMM').format(_selected)}',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: items,
                minLines: 4,
                maxLines: 8,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Dishes (one per line)',
                  hintText: 'Roti\nDal\nRice\nAloo Sabzi',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: special,
                decoration: const InputDecoration(
                    labelText: 'Special / note (optional)', hintText: 'Sweet: Jalebi'),
              ),
            ],
          ),
        ),
        actions: [
          if (existing != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: const Text('Remove', style: TextStyle(color: AppColors.danger)),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Save')),
        ],
      ),
    );
    if (result == null) return;

    setState(() => _busy = true);
    try {
      if (result == 'delete' && existing != null) {
        await widget.client.callKw({
          'model': _model,
          'method': 'unlink',
          'args': [
            [existing['id']]
          ],
          'kwargs': {},
        });
      } else if (result == 'save') {
        final text = items.text.trim();
        if (text.isEmpty) {
          _snack('Enter at least one dish.');
        } else {
          await widget.client.callKw({
            'model': _model,
            'method': 'upsert_menus',
            'args': [
              [
                {
                  'date': _isoDate.format(_selected),
                  'meal': mealKey,
                  'items': text,
                  'special': special.text.trim(),
                }
              ]
            ],
            'kwargs': {},
          });
        }
      }
      _reload();
    } catch (e) {
      _snack('Could not save: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Copies the selected day's menu to [targets]; asks first because
  /// existing menus on those days are replaced.
  Future<void> _copyTo(String label, List<DateTime> targets) async {
    if (targets.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Copy menu?', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
            'Copy ${DateFormat('EEE, d MMM').format(_selected)}\'s menu to $label '
            '(${targets.length} day${targets.length == 1 ? '' : 's'})?\n\n'
            'Menus already on those days will be replaced.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Copy')),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      final n = await widget.client.callKw({
        'model': _model,
        'method': 'copy_menu',
        'args': [],
        'kwargs': {
          'source_date': _isoDate.format(_selected),
          'target_dates': targets.map(_isoDate.format).toList(),
        },
      });
      _snack('Copied: $n menu${n == 1 ? '' : 's'} written.');
      _reload();
    } catch (e) {
      _snack('Could not copy: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Loads a whole weekly menu (from the committee's PDF) onto a date
  /// range, replacing any menus already on those dates.
  Future<void> _loadPreset() async {
    var preset = MessMenuPresets.all.first;
    final now = DateTime.now();
    var from = DateTime(now.year, now.month, now.day);
    var to = DateTime(now.year, now.month + 1, 0); // last day of this month

    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          Future<void> pick(bool isFrom) async {
            final d = await showDatePicker(
              context: ctx,
              initialDate: isFrom ? from : to,
              firstDate: DateTime(now.year - 1),
              lastDate: DateTime(now.year + 2),
            );
            if (d == null) return;
            setLocal(() {
              if (isFrom) {
                from = d;
                if (to.isBefore(from)) to = from;
              } else {
                to = d;
                if (to.isBefore(from)) from = to;
              }
            });
          }

          final days = to.difference(from).inDays + 1;
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Text('Load weekly menu', style: TextStyle(fontWeight: FontWeight.w800)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<MessMenuPreset>(
                  value: preset,
                  decoration: const InputDecoration(labelText: 'Menu', isDense: true),
                  items: [
                    for (final p in MessMenuPresets.all)
                      DropdownMenuItem(value: p, child: Text('Mess Menu - ${p.name}')),
                  ],
                  onChanged: (p) => setLocal(() => preset = p ?? preset),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => pick(true),
                        child: Text('From ${DateFormat('d MMM').format(from)}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => pick(false),
                        child: Text('To ${DateFormat('d MMM').format(to)}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Fills breakfast, lunch and dinner for $days day${days == 1 ? '' : 's'}, '
                  'following the Monday-to-Sunday table. Menus already on those dates '
                  'are replaced.',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Load')),
            ],
          );
        },
      ),
    );
    if (go != true) return;

    final records = preset.expand(from, to);
    setState(() => _busy = true);
    try {
      var written = 0;
      for (var i = 0; i < records.length; i += 60) {
        final chunk = records.sublist(i, (i + 60).clamp(0, records.length));
        final n = await widget.client.callKw({
          'model': _model,
          'method': 'upsert_menus',
          'args': [chunk],
          'kwargs': {},
        });
        written += (n as num).toInt();
      }
      _snack('Loaded $written menus.');
      _reload();
    } catch (e) {
      _snack('Could not load the menu: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _newWeeklyMenu() async {
    final written = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => WeeklyMenuEditor(client: widget.client)),
    );
    if (written != null) {
      _snack('Saved $written menus.');
      _reload();
    }
  }

  List<DateTime> _restOfWeek() {
    // The days after the selected one up to and including Sunday.
    final out = <DateTime>[];
    var d = _selected.add(const Duration(days: 1));
    while (d.weekday != DateTime.monday) {
      out.add(d);
      d = d.add(const Duration(days: 1));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, Map<String, Map<String, dynamic>>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading menu...');
        }
        if (snap.hasError) {
          return ErrorView(
            message: 'The Daily Menu module is not available on the server. Install or '
                'upgrade "RVG Mess Daily Menu & Feedback" in Odoo first.\n\n'
                '${friendlyError(snap.error)}',
          );
        }
        final menus = snap.data!;
        final key = _isoDate.format(_selected);
        final dayMenus = menus[key] ?? {};
        final today = DateTime.now();
        final days = [
          for (var i = 0; i <= _daysAhead; i++)
            DateTime(today.year, today.month, today.day).add(Duration(days: i)),
        ];

        return Column(
          children: [
            if (_busy) const LinearProgressIndicator(minHeight: 3),
            SizedBox(
              height: 78,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                itemCount: days.length,
                itemBuilder: (context, i) {
                  final d = days[i];
                  final sel = d == _selected;
                  final has = (menus[_isoDate.format(d)] ?? {}).isNotEmpty;
                  return GestureDetector(
                    onTap: () => setState(() => _selected = d),
                    child: Container(
                      width: 56,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: sel ? AppColors.primary : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: sel ? AppColors.primary : AppColors.divider, width: 1.5),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(DateFormat('EEE').format(d),
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: sel ? Colors.white70 : AppColors.textSecondary)),
                          Text('${d.day}',
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: sel ? Colors.white : AppColors.textPrimary)),
                          const SizedBox(height: 2),
                          Icon(has ? Icons.check_circle : Icons.circle_outlined,
                              size: 11,
                              color: sel
                                  ? Colors.white
                                  : (has ? AppColors.success : AppColors.divider)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  Text(DateFormat('EEEE, d MMMM yyyy').format(_selected),
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary)),
                  const SizedBox(height: 10),
                  for (final m in _meals) _mealCard(m[0], dayMenus[m[0]]),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: _busy ? null : _newWeeklyMenu,
                    icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                    label: const Text('Create new weekly menu'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _loadPreset,
                    icon: const Icon(Icons.calendar_month_outlined, size: 18),
                    label: const Text('Load a saved menu (from PDF)'),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _busy || dayMenus.isEmpty
                            ? null
                            : () => _copyTo(
                                'tomorrow', [_selected.add(const Duration(days: 1))]),
                        icon: const Icon(Icons.content_copy_outlined, size: 16),
                        label: const Text('Copy to tomorrow'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy || dayMenus.isEmpty || _restOfWeek().isEmpty
                            ? null
                            : () => _copyTo('the rest of the week', _restOfWeek()),
                        icon: const Icon(Icons.date_range_outlined, size: 16),
                        label: const Text('Copy to rest of week'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy || dayMenus.isEmpty
                            ? null
                            : () => _copyTo('the next 7 days', [
                                  for (var i = 1; i <= 7; i++)
                                    _selected.add(Duration(days: i)),
                                ]),
                        icon: const Icon(Icons.repeat, size: 16),
                        label: const Text('Copy to next 7 days'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _mealCard(String mealKey, Map<String, dynamic>? menu) {
    final color = _mealColor(mealKey);
    final dishes = menu == null ? <String>[] : dishList(odooText(menu['items']));
    final special = odooText(menu?['special']);

    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      onTap: _busy ? null : () => _edit(mealKey, menu),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_mealIcon(mealKey), size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_mealLabel(mealKey),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: color)),
              ),
              Icon(menu == null ? Icons.add_circle_outline : Icons.edit_outlined,
                  size: 20, color: AppColors.primaryDark),
            ],
          ),
          const SizedBox(height: 8),
          if (menu == null)
            const Text('Not set — tap to add the menu',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary))
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in dishes)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(d,
                        style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary)),
                  ),
              ],
            ),
            if (special.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('★ $special',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            ],
          ],
        ],
      ),
    );
  }
}
