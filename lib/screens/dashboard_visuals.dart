import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:untitled/screens/management_widgets.dart';
import 'package:untitled/services/dashboard_engine.dart';
import 'package:untitled/theme/app_colors.dart';

/// Visual building blocks for the ERP report dashboards: hero header,
/// ring trackers, KPI cards and switchable donut / bar / list charts,
/// monthly trend lines and stacked comparisons.

String formatCount(num n) {
  final s = n.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final fromEnd = s.length - i;
    buf.write(s[i]);
    if (fromEnd > 1 && fromEnd % 3 == 1 && s[i] != '-') buf.write(',');
  }
  return buf.toString();
}

String _shortLabel(String s, {int max = 9}) => s.length <= max ? s : '${s.substring(0, max - 1)}…';

BoxDecoration _cardDecoration() => BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      boxShadow: [
        BoxShadow(
            color: AppColors.primary.withOpacity(0.10), blurRadius: 14, offset: const Offset(0, 6)),
      ],
    );

Widget _cardHeader(IconData icon, String title, {Widget? trailing}) {
  return Row(
    children: [
      Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: AppColors.primary.withOpacity(0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 16, color: AppColors.primaryDark),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(title,
            style: const TextStyle(
                fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
      ),
      if (trailing != null) trailing,
    ],
  );
}

// ---------------------------------------------------------------------
// Ring gauge
// ---------------------------------------------------------------------

class _RingPainter extends CustomPainter {
  final double ratio;
  final Color color;
  final Color track;
  final double stroke;

  _RingPainter(this.ratio, this.color, this.track, this.stroke);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: 3 * math.pi / 2,
        colors: [color.withOpacity(0.55), color],
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi, false, trackPaint);
    if (ratio > 0) {
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * ratio.clamp(0.0, 1.0), false, arcPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.ratio != ratio || old.color != color || old.track != track;
}

/// Animated circular progress ring with a centre child.
class RingGauge extends StatelessWidget {
  final double ratio;
  final double size;
  final double stroke;
  final Color color;
  final Color track;
  final Widget? child;

  const RingGauge({
    Key? key,
    required this.ratio,
    this.size = 84,
    this.stroke = 9,
    required this.color,
    this.track = const Color(0x22000000),
    this.child,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: ratio.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(value, color, track, stroke),
          child: Center(child: child),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Hero header
// ---------------------------------------------------------------------

class DashHero extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> gradient;
  final String headlineLabel;
  final int value;
  final double? ratio;
  final String? ratioLabel;
  final VoidCallback? onTap;

  const DashHero({
    Key? key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradient,
    required this.headlineLabel,
    required this.value,
    this.ratio,
    this.ratioLabel,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: gradient, begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
                color: gradient.last.withOpacity(0.35), blurRadius: 18, offset: const Offset(0, 10)),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.22),
                            borderRadius: BorderRadius.circular(12)),
                        child: Icon(icon, color: Colors.white, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.15)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: value.toDouble()),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => Text(formatCount(v),
                        style: const TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            height: 1)),
                  ),
                  const SizedBox(height: 4),
                  Text(headlineLabel,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white70)),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(subtitle,
                        style: const TextStyle(fontSize: 11.5, color: Colors.white60)),
                  ],
                ],
              ),
            ),
            if (ratio != null)
              RingGauge(
                ratio: ratio!,
                size: 92,
                stroke: 10,
                color: Colors.white,
                track: Colors.white24,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${(ratio! * 100).round()}%',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white)),
                    if (ratioLabel != null)
                      Text(ratioLabel!,
                          style: const TextStyle(fontSize: 9.5, color: Colors.white70)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// KPI cards
// ---------------------------------------------------------------------

class KpiGrid extends StatelessWidget {
  final List<DashKpi> kpis;
  final int total;
  final void Function(DashKpi kpi) onTap;

  const KpiGrid({Key? key, required this.kpis, required this.total, required this.onTap})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final columns = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 600 ? 3 : 2);
      const gap = 12.0;
      final w = (c.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final k in kpis) SizedBox(width: w, child: _KpiCard(kpi: k, total: total, onTap: () => onTap(k))),
        ],
      );
    });
  }
}

class _KpiCard extends StatelessWidget {
  final DashKpi kpi;
  final int total;
  final VoidCallback onTap;

  const _KpiCard({required this.kpi, required this.total, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pct = total == 0 ? 0.0 : (kpi.count / total).clamp(0.0, 1.0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border(left: BorderSide(color: kpi.color, width: 5)),
          boxShadow: [
            BoxShadow(
                color: kpi.color.withOpacity(0.16), blurRadius: 12, offset: const Offset(0, 5)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                      color: kpi.color.withOpacity(0.14), shape: BoxShape.circle),
                  child: Icon(kpi.icon, size: 14, color: kpi.color),
                ),
                const Spacer(),
                Icon(Icons.chevron_right, size: 16, color: AppColors.textSecondary.withOpacity(0.7)),
              ],
            ),
            const SizedBox(height: 8),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: kpi.count.toDouble()),
              duration: const Duration(milliseconds: 800),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => Text(formatCount(v),
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
            ),
            const SizedBox(height: 2),
            Text(kpi.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                    height: 1.2)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 5,
                backgroundColor: kpi.color.withOpacity(0.12),
                valueColor: AlwaysStoppedAnimation(kpi.color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Tracker (ring + done / pending)
// ---------------------------------------------------------------------

class TrackerCard extends StatelessWidget {
  final DashTracker tracker;
  final VoidCallback onDoneTap;
  final VoidCallback onPendingTap;

  const TrackerCard({
    Key? key,
    required this.tracker,
    required this.onDoneTap,
    required this.onPendingTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(),
      child: Row(
        children: [
          RingGauge(
            ratio: t.ratio,
            size: 78,
            stroke: 9,
            color: t.color,
            track: t.color.withOpacity(0.14),
            child: Text('${(t.ratio * 100).round()}%',
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text('${formatCount(t.done)} of ${formatCount(t.total)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: SizedBox(
                    height: 8,
                    child: Row(
                      children: [
                        Expanded(
                            flex: (t.ratio * 1000).round().clamp(0, 1000),
                            child: Container(color: t.color)),
                        Expanded(
                            flex: ((1 - t.ratio) * 1000).round().clamp(0, 1000),
                            child: Container(color: t.color.withOpacity(0.18))),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _pill('Done ${formatCount(t.done)}', t.color, onDoneTap),
                    const SizedBox(width: 8),
                    _pill('Pending ${formatCount(t.pending)}', AppColors.textSecondary, onPendingTap),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color color, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(text,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color)),
        ),
      );
}

// ---------------------------------------------------------------------
// Category chart — switch between donut / bars / ranked list
// ---------------------------------------------------------------------

enum _CatView { donut, bars, list }

class CategoryChartCard extends StatefulWidget {
  final String title;
  final List<GroupBucket> buckets;
  final void Function(GroupBucket bucket) onTap;

  const CategoryChartCard({
    Key? key,
    required this.title,
    required this.buckets,
    required this.onTap,
  }) : super(key: key);

  @override
  State<CategoryChartCard> createState() => _CategoryChartCardState();
}

class _CategoryChartCardState extends State<CategoryChartCard> {
  late _CatView _view;

  @override
  void initState() {
    super.initState();
    _view = widget.buckets.length <= 6 ? _CatView.donut : _CatView.bars;
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.buckets.fold<int>(0, (s, b) => s + b.count);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardHeader(
            Icons.pie_chart_outline,
            widget.title,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _viewButton(Icons.donut_large_outlined, _CatView.donut),
                _viewButton(Icons.bar_chart_outlined, _CatView.bars),
                _viewButton(Icons.format_list_numbered, _CatView.list),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (total == 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No data yet', style: TextStyle(color: AppColors.textSecondary)),
            )
          else if (_view == _CatView.donut)
            _donut(total)
          else if (_view == _CatView.bars)
            _bars()
          else
            _rank(total),
        ],
      ),
    );
  }

  Widget _viewButton(IconData icon, _CatView v) {
    final active = _view == v;
    return InkWell(
      onTap: () => setState(() => _view = v),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.only(left: 4),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 16, color: active ? Colors.white : AppColors.primaryDark),
      ),
    );
  }

  Widget _donut(int total) {
    final b = widget.buckets;
    return Column(
      children: [
        SizedBox(
          width: 170,
          height: 170,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  sectionsSpace: 3,
                  centerSpaceRadius: 56,
                  pieTouchData: PieTouchData(
                    touchCallback: (event, response) {
                      if (event is FlTapUpEvent) {
                        final i = response?.touchedSection?.touchedSectionIndex ?? -1;
                        if (i >= 0 && i < b.length) widget.onTap(b[i]);
                      }
                    },
                  ),
                  sections: [
                    for (var i = 0; i < b.length; i++)
                      if (b[i].count > 0)
                        PieChartSectionData(
                          value: b[i].count.toDouble(),
                          color: managementColor(i),
                          radius: 28,
                          title: total == 0 || b[i].count / total < 0.07
                              ? ''
                              : '${(b[i].count / total * 100).round()}%',
                          titleStyle: const TextStyle(
                              fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatCount(total),
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
                  const Text('Total',
                      style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < b.length; i++)
          InkWell(
            onTap: () => widget.onTap(b[i]),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
              child: Row(
                children: [
                  Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: managementColor(i), shape: BoxShape.circle)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(b[i].label,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary)),
                  ),
                  Text(formatCount(b[i].count),
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 38,
                    child: Text('${total == 0 ? 0 : (b[i].count / total * 100).round()}%',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _bars() {
    final b = widget.buckets.take(8).toList();
    final maxV = b.fold<int>(0, (m, e) => math.max(m, e.count));
    return SizedBox(
      height: 220,
      child: BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          maxY: maxV == 0 ? 1 : maxV * 1.2,
          barTouchData: BarTouchData(
            touchCallback: (event, response) {
              if (event is FlTapUpEvent) {
                final i = response?.spot?.touchedBarGroupIndex ?? -1;
                if (i >= 0 && i < b.length) widget.onTap(b[i]);
              }
            },
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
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
                reservedSize: 38,
                getTitlesWidget: (value, meta) {
                  if (value == meta.max) return const SizedBox.shrink();
                  return Text(formatCount(value),
                      style: const TextStyle(fontSize: 9.5, color: AppColors.textSecondary));
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 34,
                getTitlesWidget: (value, meta) {
                  final i = value.toInt();
                  if (i < 0 || i >= b.length) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_shortLabel(b[i].label, max: 8),
                        style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary)),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < b.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: b[i].count.toDouble(),
                    width: 22,
                    gradient: LinearGradient(
                      colors: [managementColor(i), managementColor(i).withOpacity(0.55)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                    backDrawRodData: BackgroundBarChartRodData(
                      show: true,
                      toY: maxV == 0 ? 1 : maxV * 1.2,
                      color: managementColor(i).withOpacity(0.06),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _rank(int total) {
    final b = widget.buckets;
    final maxV = b.fold<int>(0, (m, e) => math.max(m, e.count));
    return Column(
      children: [
        for (var i = 0; i < b.length; i++)
          InkWell(
            onTap: () => widget.onTap(b[i]),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(b[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary)),
                      ),
                      Text(formatCount(b[i].count),
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textPrimary)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: maxV == 0 ? 0 : b[i].count / maxV),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: v,
                        minHeight: 9,
                        backgroundColor: managementColor(i).withOpacity(0.12),
                        valueColor: AlwaysStoppedAnimation(managementColor(i)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Trend line
// ---------------------------------------------------------------------

class TrendCard extends StatelessWidget {
  final DashTrend trend;

  const TrendCard({Key? key, required this.trend}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final pts = trend.points;
    final maxV = pts.fold<int>(0, (m, e) => math.max(m, e.value));
    final color = AppColors.primary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardHeader(Icons.show_chart, trend.title),
          const SizedBox(height: 16),
          SizedBox(
            height: 190,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: maxV == 0 ? 1 : maxV * 1.25,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) =>
                      FlLine(color: AppColors.divider, strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                lineTouchData: const LineTouchData(enabled: true),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 38,
                      getTitlesWidget: (value, meta) {
                        if (value == meta.max) return const SizedBox.shrink();
                        return Text(formatCount(value),
                            style: const TextStyle(fontSize: 9.5, color: AppColors.textSecondary));
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        final i = value.toInt();
                        if (i < 0 || i >= pts.length) return const SizedBox.shrink();
                        final step = (pts.length / 5).ceil();
                        if (i % step != 0 && i != pts.length - 1) return const SizedBox.shrink();
                        final label = pts[i].key.split(' ').first;
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_shortLabel(label, max: 4),
                              style: const TextStyle(fontSize: 9.5, color: AppColors.textSecondary)),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: [
                      for (var i = 0; i < pts.length; i++)
                        FlSpot(i.toDouble(), pts[i].value.toDouble()),
                    ],
                    isCurved: true,
                    color: color,
                    barWidth: 3.5,
                    isStrokeCapRound: true,
                    dotData: FlDotData(
                      show: true,
                      getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                          radius: 4, color: Colors.white, strokeWidth: 2.5, strokeColor: color),
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        colors: [color.withOpacity(0.30), color.withOpacity(0.0)],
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
    );
  }
}

// ---------------------------------------------------------------------
// Stacked comparison
// ---------------------------------------------------------------------

class StackedBarCard extends StatelessWidget {
  final DashStack stack;

  const StackedBarCard({Key? key, required this.stack}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final cats = stack.categories;
    final totals = [
      for (var c = 0; c < cats.length; c++)
        stack.values.fold<int>(0, (s, series) => s + series[c]),
    ];
    final maxV = totals.fold<int>(0, (m, e) => math.max(m, e));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardHeader(Icons.stacked_bar_chart, stack.title),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            children: [
              for (var s = 0; s < stack.series.length; s++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                        width: 10,
                        height: 10,
                        decoration:
                            BoxDecoration(color: managementColor(s), shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(stack.series[s],
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: maxV == 0 ? 1 : maxV * 1.2,
                barTouchData: BarTouchData(enabled: true),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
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
                      reservedSize: 38,
                      getTitlesWidget: (value, meta) {
                        if (value == meta.max) return const SizedBox.shrink();
                        return Text(formatCount(value),
                            style: const TextStyle(fontSize: 9.5, color: AppColors.textSecondary));
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 34,
                      getTitlesWidget: (value, meta) {
                        final i = value.toInt();
                        if (i < 0 || i >= cats.length) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_shortLabel(cats[i], max: 9),
                              style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textSecondary)),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var c = 0; c < cats.length; c++)
                    BarChartGroupData(
                      x: c,
                      barRods: [
                        BarChartRodData(
                          toY: totals[c].toDouble(),
                          width: 28,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                          rodStackItems: () {
                            final items = <BarChartRodStackItem>[];
                            double from = 0;
                            for (var s = 0; s < stack.series.length; s++) {
                              final v = stack.values[s][c].toDouble();
                              items.add(BarChartRodStackItem(from, from + v, managementColor(s)));
                              from += v;
                            }
                            return items;
                          }(),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
