import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/services/mess_menu_presets.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Lets the mess manager enter a new Monday-to-Sunday menu (the committee's
/// fortnightly/monthly table) and apply it to a date range, so a new menu
/// never needs a developer. Pops with the number of menus written.
class WeeklyMenuEditor extends StatefulWidget {
  final OdooClient client;

  const WeeklyMenuEditor({Key? key, required this.client}) : super(key: key);

  @override
  State<WeeklyMenuEditor> createState() => _WeeklyMenuEditorState();
}

class _WeeklyMenuEditorState extends State<WeeklyMenuEditor> {
  static const List<String> _dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static const List<List<String>> _meals = [
    ['breakfast', 'Breakfast'],
    ['lunch', 'Lunch / Tiffin'],
    ['dinner', 'Dinner'],
  ];

  final Map<String, TextEditingController> _items = {};
  final Map<String, TextEditingController> _special = {};
  int _day = DateTime.monday;
  MessMenuPreset? _start;
  late DateTime _from;
  late DateTime _to;
  bool _saving = false;

  String _k(int day, String meal) => '$day|$meal';

  @override
  void initState() {
    super.initState();
    for (var d = 1; d <= 7; d++) {
      for (final m in _meals) {
        _items[_k(d, m[0])] = TextEditingController();
        _special[_k(d, m[0])] = TextEditingController();
      }
    }
    final now = DateTime.now();
    _from = DateTime(now.year, now.month, now.day);
    _to = _from.add(const Duration(days: 14));
  }

  @override
  void dispose() {
    for (final c in [..._items.values, ..._special.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fillFrom(MessMenuPreset? preset) {
    setState(() {
      _start = preset;
      for (var d = 1; d <= 7; d++) {
        for (final m in _meals) {
          final entry = preset?.week[d]?[m[0]];
          _items[_k(d, m[0])]!.text = entry?.dishes.join('\n') ?? '';
          _special[_k(d, m[0])]!.text = entry?.special ?? '';
        }
      }
    });
  }

  bool _dayHasMenu(int day) =>
      _meals.any((m) => _items[_k(day, m[0])]!.text.trim().isNotEmpty);

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pick(bool isFrom) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: isFrom ? _from : _to,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (d == null) return;
    setState(() {
      if (isFrom) {
        _from = d;
        if (_to.isBefore(_from)) _to = _from;
      } else {
        _to = d;
        if (_to.isBefore(_from)) _from = _to;
      }
    });
  }

  List<Map<String, dynamic>> _records() {
    String two(int n) => n.toString().padLeft(2, '0');
    final out = <Map<String, dynamic>>[];
    var d = _from;
    while (!d.isAfter(_to)) {
      for (final m in _meals) {
        final items = _items[_k(d.weekday, m[0])]!.text.trim();
        if (items.isEmpty) continue;
        out.add({
          'date': '${d.year}-${two(d.month)}-${two(d.day)}',
          'meal': m[0],
          'items': items,
          'special': _special[_k(d.weekday, m[0])]!.text.trim(),
        });
      }
      d = d.add(const Duration(days: 1));
    }
    return out;
  }

  Future<void> _apply() async {
    final records = _records();
    if (records.isEmpty) {
      _snack('Enter at least one dish for a day inside the chosen dates.');
      return;
    }
    final days = _to.difference(_from).inDays + 1;
    final fmt = DateFormat('d MMM yyyy');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Apply this menu?', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          '${records.length} meals will be set for $days day${days == 1 ? '' : 's'} '
          '(${fmt.format(_from)} to ${fmt.format(_to)}).\n\n'
          'Menus already on those dates will be replaced, and students will see them '
          'straight away.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply')),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _saving = true);
    try {
      var written = 0;
      for (var i = 0; i < records.length; i += 60) {
        final chunk = records.sublist(i, (i + 60).clamp(0, records.length));
        final n = await widget.client.callKw({
          'model': 'rvg.mess.menu',
          'method': 'upsert_menus',
          'args': [chunk],
          'kwargs': {},
        });
        written += (n as num).toInt();
      }
      if (mounted) Navigator.of(context).pop(written);
    } catch (e) {
      _snack('Could not save the menu: ${friendlyError(e)}');
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM');
    return Scaffold(
      appBar: AppBar(title: const Text('New weekly menu')),
      body: AppScreenBackground(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  const Text(
                    'Enter the Monday–Sunday table once, then choose the dates it applies to.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<MessMenuPreset?>(
                    value: _start,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Start from', isDense: true),
                    items: [
                      const DropdownMenuItem<MessMenuPreset?>(
                          value: null, child: Text('Blank')),
                      for (final p in MessMenuPresets.all)
                        DropdownMenuItem<MessMenuPreset?>(
                            value: p, child: Text('Copy of ${p.name}')),
                    ],
                    onChanged: _saving ? null : _fillFrom,
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var d = 1; d <= 7; d++)
                          AppFilterChip(
                            label: '${_dayNames[d - 1].substring(0, 3)}${_dayHasMenu(d) ? ' ✓' : ''}',
                            selected: _day == d,
                            onTap: () => setState(() => _day = d),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(_dayNames[_day - 1],
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
                  const SizedBox(height: 8),
                  for (final m in _meals)
                    AppCard(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m[1],
                              style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.primaryDark)),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _items[_k(_day, m[0])],
                            enabled: !_saving,
                            minLines: 3,
                            maxLines: 8,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Dishes (one per line)',
                              alignLabelWithHint: true,
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _special[_k(_day, m[0])],
                            enabled: !_saving,
                            decoration: const InputDecoration(
                              labelText: 'Special / note (optional)',
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  const Text('Apply to dates',
                      style: TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _saving ? null : () => _pick(true),
                          child: Text('From ${fmt.format(_from)}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _saving ? null : () => _pick(false),
                          child: Text('To ${fmt.format(_to)}'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withOpacity(0.08),
                      blurRadius: 10,
                      offset: const Offset(0, -2)),
                ],
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _saving ? null : _apply,
                    icon: _saving
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_circle_outline, size: 18),
                    label: Text(_saving ? 'Saving...' : 'Apply menu'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
