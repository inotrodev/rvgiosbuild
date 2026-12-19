import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:untitled/screens/rajasthan_districts.dart';
import 'package:untitled/theme/app_colors.dart';

/// Analysis reports for the Interviewer Dashboard, each in its own style:
/// gender (donut) and seat category (columns) side by side, rank holders and
/// attempts (rings), hostel (bars), ranking 1 to 50 (tiles), IPCC average
/// (columns), state (donut) and native place (grouped by district).
/// Everything is worked out on the device from one list of applications, so
/// the "Group by gender" switch needs no further server call.

const Color _femaleColor = Color(0xFFC99454);
const Color _maleColor = Color(0xFF1F3A5F);
const Color _otherColor = Color(0xFF94A3B8);
const Color _accent = Color(0xFF0A7C82);
const Color _accentDark = Color(0xFF1F3A5F);
const List<Color> _palette = [
  Color(0xFF0A7C82),
  Color(0xFFC99454),
  Color(0xFF1F3A5F),
  Color(0xFF8E5C32),
  Color(0xFF4FA8AD),
  Color(0xFFE0B77E),
  Color(0xFF4A6D8C),
  Color(0xFF0C464F),
  Color(0xFFB5652F),
  Color(0xFF8296AB),
];

enum Gender { female, male, other }

class Applicant {
  final int id;
  final Gender gender;
  final String category;
  final String hostel;
  final String state;
  final String nativePlace;
  final int? rank;
  final double? ipcc;
  final bool firstAttempt;

  /// How many of the two IPC/Inter groups have marks entered.
  final int groups;

  const Applicant({
    required this.id,
    required this.gender,
    required this.category,
    required this.hostel,
    required this.state,
    required this.nativePlace,
    required this.rank,
    required this.ipcc,
    required this.firstAttempt,
    required this.groups,
  });

  static const List<String> fields = [
    'gender',
    'hostel_seat_type',
    'hostel_name',
    'personal_state_name',
    'x_native_place',
    'ipc_inter_rank',
    'ipcc_average',
    'passed_single_attempt',
    'grouponeobtainmarkstotal',
    'grouptwoobtainmarkstotal',
    'grouponepercentage',
    'grouptwopercentage',
  ];

  /// Odoo sends empty values as `false` and many2one values as `[id, name]`.
  static String _text(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List) return v.length > 1 ? v[1].toString().trim() : '';
    return v.toString().trim();
  }

  static double _number(dynamic v) =>
      double.tryParse(_text(v).replaceAll('%', '')) ?? 0;

  factory Applicant.fromOdoo(Map<dynamic, dynamic> r) {
    final gender = _text(r['gender']).toLowerCase();
    final rankText = RegExp(r'\d+').firstMatch(_text(r['ipc_inter_rank']))?.group(0);
    final rank = rankText == null ? null : int.tryParse(rankText);
    final ipcc = _number(r['ipcc_average']);
    final groupOne = _number(r['grouponeobtainmarkstotal']) > 0 ||
        _number(r['grouponepercentage']) > 0;
    final groupTwo = _number(r['grouptwoobtainmarkstotal']) > 0 ||
        _number(r['grouptwopercentage']) > 0;
    return Applicant(
      id: r['id'] as int,
      gender: gender.startsWith('f')
          ? Gender.female
          : gender.startsWith('m')
              ? Gender.male
              : Gender.other,
      category: _text(r['hostel_seat_type']),
      hostel: _text(r['hostel_name']),
      state: _text(r['personal_state_name']),
      nativePlace: _text(r['x_native_place']).replaceAll(RegExp(r'\s+'), ' '),
      rank: (rank != null && rank > 0) ? rank : null,
      ipcc: (ipcc > 0 && ipcc <= 100) ? ipcc : null,
      firstAttempt: _text(r['passed_single_attempt']).toLowerCase() == 'yes',
      groups: (groupOne ? 1 : 0) + (groupTwo ? 1 : 0),
    );
  }
}

/// One column of a report: a label and the applicants that fall under it.
class _Group {
  final String label;
  final List<Applicant> members = [];

  _Group(this.label);

  int count(Gender g) => members.where((a) => a.gender == g).length;
}

/// Groups by text ignoring capitals, biggest group first. Blank values are
/// left out.
List<_Group> _groupBy(List<Applicant> all, String Function(Applicant) key) {
  final groups = <String, _Group>{};
  for (final a in all) {
    final value = key(a);
    if (value.isEmpty) continue;
    groups.putIfAbsent(value.toLowerCase(), () => _Group(value)).members.add(a);
  }
  return groups.values.toList()
    ..sort((a, b) {
      final bySize = b.members.length.compareTo(a.members.length);
      return bySize != 0 ? bySize : a.label.compareTo(b.label);
    });
}

const String _unmatched = 'District not identified';

/// Native places grouped by Rajasthan district, biggest first; places that
/// couldn't be matched come last.
List<_Group> _districtGroups(List<Applicant> all) {
  final groups = _groupBy(
      all,
      (a) => a.nativePlace.isEmpty
          ? ''
          : rajasthanDistrict(a.nativePlace) ?? _unmatched);
  final unmatched = groups.indexWhere((g) => g.label == _unmatched);
  if (unmatched >= 0) groups.add(groups.removeAt(unmatched));
  return groups;
}
List<_Group> _genderGroups(List<Applicant> all) {
  _Group of(String label, Gender g) =>
      _Group(label)..members.addAll(all.where((a) => a.gender == g));
  final other = of('Not entered', Gender.other);
  return [
    of('Female', Gender.female),
    of('Male', Gender.male),
    if (other.members.isNotEmpty) other,
  ];
}

/// Rank holders, then everyone split by how they cleared IPC/Inter. A rank
/// holder is also counted in one of the other three.
List<_Group> _attemptGroups(List<Applicant> all) {
  bool both(Applicant a) => a.firstAttempt && a.groups == 2;
  bool single(Applicant a) => a.firstAttempt && a.groups == 1;
  _Group of(String label, bool Function(Applicant) test) =>
      _Group(label)..members.addAll(all.where(test));
  return [
    of('Rank holders', (a) => a.rank != null),
    of('1st attempt both groups', both),
    of('1st attempt single group', single),
    of('Others', (a) => !both(a) && !single(a)),
  ];
}

/// One group per rank from 1 to 50 that someone holds, lowest rank first.
List<_Group> _rankGroups(List<Applicant> all) {
  final groups = <int, _Group>{};
  for (final a in all) {
    final rank = a.rank;
    if (rank == null || rank > 50) continue;
    groups.putIfAbsent(rank, () => _Group('Rank $rank')).members.add(a);
  }
  return [for (final rank in groups.keys.toList()..sort()) groups[rank]!];
}

/// 50–65% up to 95–100%. A boundary value belongs to the higher range.
List<_Group> _ipccGroups(List<Applicant> all) {
  final groups = [for (var from = 50; from < 100; from += 5) _Group('$from–${from + 5}%')];
  for (final a in all) {
    final v = a.ipcc;
    if (v == null || v < 50) continue;
    var index = ((v - 50) / 5).floor();
    if (index >= groups.length) index = groups.length - 1; // exactly 100%
    groups[index].members.add(a);
  }
  return groups;
}

String _average(Iterable<Applicant> list) {
  final values = [
    for (final a in list)
      if (a.ipcc != null) a.ipcc!
  ];
  if (values.isEmpty) return '-';
  return '${(values.reduce((a, b) => a + b) / values.length).toStringAsFixed(2)}%';
}

class InterviewerAnalytics extends StatelessWidget {
  final List<Applicant> applicants;
  final bool isWide;
  final bool byGender;
  final ValueChanged<bool> onByGenderChanged;
  final void Function(String title, List<int> ids) onOpenGroup;

  const InterviewerAnalytics({
    super.key,
    required this.applicants,
    required this.isWide,
    required this.byGender,
    required this.onByGenderChanged,
    required this.onOpenGroup,
  });

  /// Tapping any slice, bar, ring or tile opens the applications in it.
  _OnGroup _open(String title) =>
      (g) => onOpenGroup('$title: ${g.label}', [for (final a in g.members) a.id]);

  Widget _averageHeader() {
    Widget figure(String label, String value, Color color) => Expanded(
          child: Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w800, color: color)),
                ),
                Text(label,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          figure('IPCC average', _average(applicants), _accentDark),
          if (byGender) ...[
            figure('Female average',
                _average(applicants.where((a) => a.gender == Gender.female)), _femaleColor),
            figure('Male average',
                _average(applicants.where((a) => a.gender == Gender.male)), _maleColor),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ranks = _rankGroups(applicants);
    final noIpcc = applicants.where((a) => a.ipcc == null).length;
    final below50 = applicants.where((a) => a.ipcc != null && a.ipcc! < 50).length;
    int blank(String Function(Applicant) key) =>
        applicants.where((a) => key(a).isEmpty).length;

    final gender = _ReportCard(
      title: 'By Gender',
      icon: Icons.people_outline,
      color: _femaleColor,
      groups: _genderGroups(applicants),
      footer: 'Total: ${applicants.length}',
      chart: (groups) => _Donut(
        groups: groups,
        colors: const [_femaleColor, _maleColor, _otherColor],
        byGender: false,
        onTap: _open('By Gender'),
      ),
    );
    // Always split, so this shows gender within each seat category.
    final category = _ReportCard(
      title: 'By Category',
      icon: Icons.king_bed_outlined,
      color: _maleColor,
      groups: _groupBy(applicants, (a) => a.category),
      footer: 'Not entered: ${blank((a) => a.category)}',
      chart: (groups) => _Columns(groups: groups, onTap: _open('By Category')),
    );
    final attempts = _ReportCard(
      title: 'Rank Holders & Attempts',
      icon: Icons.emoji_events_outlined,
      color: const Color(0xFFC99454),
      groups: _attemptGroups(applicants),
      footer: 'Rank holders are also counted in the attempt rings.',
      chart: (groups) => _Rings(
        groups: groups,
        total: applicants.length,
        byGender: byGender,
        onTap: _open('Rank Holders & Attempts'),
      ),
    );
    final hostel = _ReportCard(
      title: 'Hostel-wise',
      icon: Icons.apartment_outlined,
      color: const Color(0xFF0A7C82),
      groups: _groupBy(applicants, (a) => a.hostel),
      footer: 'Hostel not entered: ${blank((a) => a.hostel)}',
      chart: (groups) =>
          _HorizontalBars(groups: groups, byGender: byGender, onTap: _open('Hostel-wise')),
    );
    final ranking = _ReportCard(
      title: 'Ranking (1 to 50)',
      icon: Icons.leaderboard_outlined,
      color: const Color(0xFFB5652F),
      groups: ranks,
      footer:
          'Rank holders (1 to 50): ${ranks.fold<int>(0, (sum, g) => sum + g.members.length)}',
      chart: (groups) =>
          _Medals(groups: groups, byGender: byGender, onTap: _open('Ranking (1 to 50)')),
    );
    final ipcc = _ReportCard(
      title: 'IPCC Average',
      icon: Icons.bar_chart,
      color: _accentDark,
      groups: _ipccGroups(applicants),
      header: _averageHeader(),
      footer: 'Below 50%: $below50  ·  Not entered: $noIpcc',
      chart: (groups) =>
          _Columns(groups: groups, split: byGender, onTap: _open('IPCC Average')),
    );
    final states = _ReportCard(
      title: 'State-wise',
      icon: Icons.map_outlined,
      color: const Color(0xFF2B5278),
      groups: _groupBy(applicants, (a) => a.state),
      footer: 'State not entered: ${blank((a) => a.state)}',
      chart: (groups) => _Donut(
        groups: groups,
        colors: _palette,
        byGender: byGender,
        onTap: _open('State-wise'),
      ),
    );
    final places = _ReportCard(
      title: 'Native Place by District',
      icon: Icons.place_outlined,
      color: const Color(0xFFAA7540),
      groups: _districtGroups(applicants),
      footer: 'Native place not entered: ${blank((a) => a.nativePlace)}',
      chart: (groups) => _Districts(
        groups: groups,
        byGender: byGender,
        onOpenDistrict: _open('District'),
        onOpenPlace: _open('Native Place'),
      ),
    );

    Widget sideBySide(Widget left, Widget right) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            SizedBox(width: isWide ? 16 : 10),
            Expanded(child: right),
          ],
        );

    final rest = [attempts, hostel, ranking, ipcc, states, places];
    const gap = SizedBox(height: 16);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Analysis Reports',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary)),
            ),
            FilterChip(
              label: const Text('Group by gender'),
              selected: byGender,
              onSelected: onByGenderChanged,
              selectedColor: _accent.withValues(alpha: 0.18),
              checkmarkColor: _accentDark,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 14,
            children: [
              const _Legend(color: _femaleColor, label: 'Female'),
              const _Legend(color: _maleColor, label: 'Male'),
              if (applicants.any((a) => a.gender == Gender.other))
                const _Legend(color: _otherColor, label: 'Not entered'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        sideBySide(gender, category),
        gap,
        if (isWide)
          for (var i = 0; i < rest.length; i += 2) ...[
            sideBySide(rest[i], rest[i + 1]),
            gap,
          ]
        else
          for (final card in rest) ...[card, gap],
      ],
    );
  }
}

typedef _OnGroup = void Function(_Group);

/// "F 3 · M 5" for one group.
String _split(_Group g) =>
    'F ${g.count(Gender.female)}  ·  M ${g.count(Gender.male)}';

int _largest(Iterable<int> values) => values.fold<int>(1, math.max);

class _Legend extends StatelessWidget {
  final Color color;
  final String label;

  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }
}

/// The frame shared by every report: coloured icon, title, chart and footer.
class _ReportCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<_Group> groups;
  final Widget Function(List<_Group>) chart;
  final Widget? header;
  final String? footer;

  const _ReportCard({
    required this.title,
    required this.icon,
    required this.color,
    required this.groups,
    required this.chart,
    this.header,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(Colors.white, color, 0.09)!, Colors.white],
          stops: const [0, 0.45],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
              color: color.withValues(alpha: 0.14),
              blurRadius: 12,
              offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                    color: color, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 16, color: Colors.white),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (header != null) header!,
          if (groups.every((g) => g.members.isEmpty))
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No data yet',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            )
          else
            chart(groups),
          if (footer != null) ...[
            const SizedBox(height: 10),
            Text(footer!,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}

/// Shows the first [initial] items, with a button for the rest.
class _ShowMore extends StatefulWidget {
  final int count;
  final int initial;
  final Widget Function(int visible) builder;

  const _ShowMore({required this.count, required this.initial, required this.builder});

  @override
  State<_ShowMore> createState() => _ShowMoreState();
}

class _ShowMoreState extends State<_ShowMore> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final visible = _all ? widget.count : math.min(widget.count, widget.initial);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.builder(visible),
        if (widget.count > widget.initial)
          TextButton(
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? 'Show less' : 'Show all ${widget.count}'),
          ),
      ],
    );
  }
}

/// Donut chart with a tappable list of the slices under it.
class _Donut extends StatelessWidget {
  final List<_Group> groups;
  final List<Color> colors;
  final bool byGender;
  final _OnGroup onTap;

  const _Donut({
    required this.groups,
    required this.colors,
    required this.byGender,
    required this.onTap,
  });

  Widget _row(int i) {
    final g = groups[i];
    return InkWell(
      onTap: g.members.isEmpty ? null : () => onTap(g),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                  color: colors[i % colors.length], shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(g.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary)),
                  if (byGender)
                    Text(_split(g),
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                ],
              ),
            ),
            Text('${g.members.length}',
                style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = groups.fold<int>(0, (sum, g) => sum + g.members.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final size = math.min(constraints.maxWidth, 170.0);
          return Center(
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PieChart(PieChartData(
                    startDegreeOffset: -90,
                    sectionsSpace: 2,
                    centerSpaceRadius: size * 0.29,
                    sections: [
                      for (var i = 0; i < groups.length; i++)
                        if (groups[i].members.isNotEmpty)
                          PieChartSectionData(
                            value: groups[i].members.length.toDouble(),
                            color: colors[i % colors.length],
                            radius: size * 0.19,
                            showTitle: false,
                          ),
                    ],
                  )),
                  Text('$total',
                      style: TextStyle(
                          fontSize: size * 0.14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary)),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 10),
        _ShowMore(
          count: groups.length,
          initial: 8,
          builder: (visible) => Column(
            children: [for (var i = 0; i < visible; i++) _row(i)],
          ),
        ),
      ],
    );
  }
}

/// A column per group, each its own colour, or female and male columns side
/// by side when [split]. Scrolls sideways when the groups don't fit.
class _Columns extends StatefulWidget {
  final List<_Group> groups;
  final bool split;
  final _OnGroup onTap;

  const _Columns({required this.groups, required this.onTap, this.split = true});

  @override
  State<_Columns> createState() => _ColumnsState();
}

class _ColumnsState extends State<_Columns> {
  static const double _barHeight = 130;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// (count, colour) for each column drawn for one group.
  List<(int, Color)> _values(int index) {
    final g = widget.groups[index];
    if (!widget.split) {
      return [(g.members.length, _palette[index % _palette.length])];
    }
    final other = g.count(Gender.other);
    return [
      (g.count(Gender.female), _femaleColor),
      (g.count(Gender.male), _maleColor),
      if (other > 0) (other, _otherColor),
    ];
  }

  Widget _group(int index, int max, double width) {
    final g = widget.groups[index];
    final values = _values(index);
    final barWidth = math.min(30.0, (width - 8) / values.length - 2);
    final scaler = MediaQuery.textScalerOf(context);

    return InkWell(
      onTap: g.members.isEmpty ? null : () => widget.onTap(g),
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            SizedBox(
              height: _barHeight + scaler.scale(12) * 1.6 + 4,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (count, color) in values)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('$count',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.textPrimary)),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              width: barWidth,
                              height: count == 0
                                  ? 2
                                  : math.max(4.0, _barHeight * count / max),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [color, color.withValues(alpha: 0.6)],
                                ),
                                borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            SizedBox(
              height: scaler.scale(11) * 1.3 * 2 + 6,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
                child: Tooltip(
                  message: g.label,
                  child: Text(g.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 11,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.groups.length;
    final max = _largest([
      for (var i = 0; i < count; i++)
        for (final (n, _) in _values(i)) n
    ]);
    final columns = _largest([for (var i = 0; i < count; i++) _values(i).length]);

    return LayoutBuilder(builder: (context, constraints) {
      // Spread across the card, but never too thin or too wide to read.
      final width = (constraints.maxWidth / widget.groups.length)
          .clamp(math.max<double>(40, columns * 15), 100.0);
      return Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 10),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [for (var i = 0; i < count; i++) _group(i, max, width)],
            ),
          ),
        ),
      );
    });
  }
}

/// One progress ring per group, showing its share of all applicants. Rings
/// rather than a pie because the groups can overlap.
class _Rings extends StatelessWidget {
  static const List<Color> _colors = [
    Color(0xFFC99454),
    Color(0xFF0A7C82),
    Color(0xFF1F3A5F),
    Color(0xFF8E5C32),
  ];

  final List<_Group> groups;
  final int total;
  final bool byGender;
  final _OnGroup onTap;

  const _Rings({
    required this.groups,
    required this.total,
    required this.byGender,
    required this.onTap,
  });

  Widget _ring(int i, double width) {
    final g = groups[i];
    final color = _colors[i % _colors.length];
    final share = total == 0 ? 0.0 : g.members.length / total;

    return InkWell(
      onTap: g.members.isEmpty ? null : () => onTap(g),
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            children: [
              SizedBox(
                width: 86,
                height: 86,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CircularProgressIndicator(
                        value: share,
                        strokeWidth: 9,
                        strokeCap: StrokeCap.round,
                        color: color,
                        backgroundColor: color.withValues(alpha: 0.15),
                      ),
                    ),
                    Center(
                      child: Text('${g.members.length}',
                          style: TextStyle(
                              fontSize: 22, fontWeight: FontWeight.w800, color: color)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(g.label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary)),
              Text(byGender ? _split(g) : '${(share * 100).round()}%',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final perRow = constraints.maxWidth >= 440 ? 4 : 2;
      final width = constraints.maxWidth / perRow;
      return Wrap(
        children: [for (var i = 0; i < groups.length; i++) _ring(i, width)],
      );
    });
  }
}

/// Horizontal bars, a different colour for each, split female/male when
/// grouping by gender.
class _HorizontalBars extends StatelessWidget {
  final List<_Group> groups;
  final bool byGender;
  final _OnGroup onTap;

  const _HorizontalBars({
    required this.groups,
    required this.byGender,
    required this.onTap,
  });

  Widget _bar(int i, int max) {
    final g = groups[i];
    final total = g.members.length;
    final color = _palette[i % _palette.length];
    final female = g.count(Gender.female);
    final male = g.count(Gender.male);

    Widget part(int n, Color c) => n == 0
        ? const SizedBox.shrink()
        : Expanded(flex: n, child: ColoredBox(color: c));

    return InkWell(
      onTap: () => onTap(g),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(g.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary)),
                ),
                if (byGender)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(_split(g),
                        style: const TextStyle(
                            fontSize: 11.5, color: AppColors.textSecondary)),
                  ),
                Text('$total',
                    style: TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w800, color: color)),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Container(
                height: 14,
                color: color.withValues(alpha: 0.14),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: total / max,
                  heightFactor: 1,
                  child: byGender
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            part(female, _femaleColor),
                            part(male, _maleColor),
                            part(total - female - male, _otherColor),
                          ],
                        )
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                                colors: [color.withValues(alpha: 0.55), color]),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final max = _largest([for (final g in groups) g.members.length]);
    return _ShowMore(
      count: groups.length,
      initial: 10,
      builder: (visible) => Column(
        children: [for (var i = 0; i < visible; i++) _bar(i, max)],
      ),
    );
  }
}

/// A coloured tile per rank; gold, silver and bronze for the first three.
class _Medals extends StatelessWidget {
  final List<_Group> groups;
  final bool byGender;
  final _OnGroup onTap;

  const _Medals({required this.groups, required this.byGender, required this.onTap});

  Color _color(_Group g, int i) {
    switch (g.label) {
      case 'Rank 1':
        return const Color(0xFFD97706);
      case 'Rank 2':
        return const Color(0xFF64748B);
      case 'Rank 3':
        return const Color(0xFF8E5C32);
    }
    return _palette[i % _palette.length];
  }

  Widget _tile(int i) {
    final g = groups[i];
    final color = _color(g, i);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onTap(g),
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          width: byGender ? 92 : 76,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color.withValues(alpha: 0.82), color],
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Text(g.label,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
              Text('${g.members.length}',
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
              if (byGender)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(_split(g),
                      style: const TextStyle(fontSize: 10.5, color: Colors.white)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ShowMore(
      count: groups.length,
      initial: 20,
      builder: (visible) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (var i = 0; i < visible; i++) _tile(i)],
      ),
    );
  }
}

/// One row per district; tapping a row shows the native places in it.
class _Districts extends StatefulWidget {
  final List<_Group> groups;
  final bool byGender;
  final _OnGroup onOpenDistrict;
  final _OnGroup onOpenPlace;

  const _Districts({
    required this.groups,
    required this.byGender,
    required this.onOpenDistrict,
    required this.onOpenPlace,
  });

  @override
  State<_Districts> createState() => _DistrictsState();
}

class _DistrictsState extends State<_Districts> {
  final Set<String> _expanded = {};

  Widget _district(int i) {
    final g = widget.groups[i];
    final color =
        g.label == _unmatched ? _otherColor : _palette[i % _palette.length];
    final open = _expanded.contains(g.label);
    final places = _groupBy(g.members, (a) => a.nativePlace);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: open ? 0.6 : 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() =>
                open ? _expanded.remove(g.label) : _expanded.add(g.label)),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Container(
                    constraints: const BoxConstraints(minWidth: 38),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    decoration: BoxDecoration(
                        color: color, borderRadius: BorderRadius.circular(10)),
                    child: Text('${g.members.length}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Colors.white)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.label,
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary)),
                        Text(
                            '${places.length} ${places.length == 1 ? 'place' : 'places'}'
                            '${widget.byGender ? '  ·  ${_split(g)}' : ''}',
                            style: const TextStyle(
                                fontSize: 11.5, color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                  Icon(open ? Icons.expand_less : Icons.expand_more,
                      color: AppColors.textSecondary),
                ],
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Bubbles(
                      groups: places,
                      byGender: widget.byGender,
                      onTap: widget.onOpenPlace),
                  TextButton.icon(
                    onPressed: () => widget.onOpenDistrict(g),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text('Open all ${g.members.length}'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ShowMore(
      count: widget.groups.length,
      initial: 10,
      builder: (visible) => Column(
        children: [for (var i = 0; i < visible; i++) _district(i)],
      ),
    );
  }
}
/// Colourful bubbles, biggest group first and drawn largest.
class _Bubbles extends StatelessWidget {
  final List<_Group> groups;
  final bool byGender;
  final _OnGroup onTap;

  const _Bubbles({required this.groups, required this.byGender, required this.onTap});

  Widget _bubble(int i, int max) {
    final g = groups[i];
    final color = _palette[i % _palette.length];
    final size = 12 + 4 * g.members.length / max;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onTap(g),
        borderRadius: BorderRadius.circular(30),
        child: Ink(
          padding: EdgeInsets.symmetric(horizontal: size, vertical: size * 0.55),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: color, width: 1.4),
          ),
          child: Text(
            '${g.label}  ${g.members.length}'
            '${byGender ? '  (${_split(g)})' : ''}',
            style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w700,
                color: Color.lerp(color, Colors.black, 0.35)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final max = _largest([for (final g in groups) g.members.length]);
    return _ShowMore(
      count: groups.length,
      initial: 20,
      builder: (visible) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (var i = 0; i < visible; i++) _bubble(i, max)],
      ),
    );
  }
}
