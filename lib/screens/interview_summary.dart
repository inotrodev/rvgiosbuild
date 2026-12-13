import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class _InterviewerStat {
  final String name;
  int total = 0;
  int rankHolders = 0;

  _InterviewerStat(this.name);
}

/// "Interview Summary" — a leaderboard of how many interviews each
/// interviewer has taken (highest count on top, top name highlighted),
/// plus an analysis of how many of the students each interviewer saw
/// went on to be a rank holder (`ipc_inter_rank` set).
class InterviewSummaryScreen extends StatefulWidget {
  final OdooClient client;

  const InterviewSummaryScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<InterviewSummaryScreen> createState() => _InterviewSummaryScreenState();
}

class _InterviewSummaryScreenState extends State<InterviewSummaryScreen> {
  static const Color _brandPurple = Color(0xFF8B5CF6);
  static const Color _brandPurpleDark = Color(0xFF6D3FC4);

  // Applications that have actually been through an interview — assigned
  // to an interviewer and progressed past "Validated By Admin".
  static const List<dynamic> _domain = [
    ['assigned_to', '!=', false],
    ['application_type', '=', 'New'],
    ['current_term', '=', 41],
    '|',
    '|',
    '|',
    ['state', '=', 'Approved By Interviewer'],
    ['state', '=', 'Approved By Admission committee'],
    ['state', '=', 'Provisional Admission'],
    ['state', '=', 'Student'],
  ];

  static const List<Color> _palette = [
    Color(0xFF8B5CF6),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFF3B82F6),
    Color(0xFF06B6D4),
    Color(0xFFEC4899),
    Color(0xFF64748B),
  ];

  Color _paletteColor(int i) => _palette[i % _palette.length];

  late Future<List<_InterviewerStat>> _statsFuture;

  @override
  void initState() {
    super.initState();
    _statsFuture = _fetchStats();
  }

  Future<void> _refresh() async {
    setState(() => _statsFuture = _fetchStats());
    await _statsFuture;
  }

  bool _has(dynamic v) => v != null && v != false && v.toString().trim().isNotEmpty;

  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  Future<List<_InterviewerStat>> _fetchStats() async {
    try {
      final response = await widget.client.callKw({
        'model': 'student.application',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': _domain,
          'fields': ['assigned_to', 'ipc_inter_rank'],
          'limit': 5000,
        },
      });

      final byName = <String, _InterviewerStat>{};
      for (final r in (response as List)) {
        final name = _val(r['assigned_to']);
        if (name.isEmpty) continue;
        final stat = byName.putIfAbsent(name, () => _InterviewerStat(name));
        stat.total += 1;
        if (_has(r['ipc_inter_rank'])) stat.rankHolders += 1;
      }

      final list = byName.values.toList();
      list.sort((a, b) => b.total.compareTo(a.total));
      return list;
    } catch (e) {
      print('Error fetching interview summary: $e');
      rethrow;
    }
  }

  String _initials(String name) {
    if (name.isEmpty) return '?';
    final parts = name.trim().split(RegExp(r'\s+'));
    final first = parts.first.isNotEmpty ? parts.first[0] : '';
    final last = parts.length > 1 && parts.last.isNotEmpty ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }

  Widget _summaryTile({
    required String title,
    required String value,
    required IconData icon,
    required List<Color> gradientColors,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradientColors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(color: gradientColors.first.withOpacity(0.35), blurRadius: 14, offset: const Offset(0, 8)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.22), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: Colors.white, size: 18),
            ),
            const SizedBox(height: 12),
            Text(value, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
            const SizedBox(height: 2),
            Text(title,
                maxLines: 2,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white70)),
          ],
        ),
      ),
    );
  }

  Widget _sectionCard({required String title, required IconData icon, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: _brandPurple.withOpacity(0.10), blurRadius: 14, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 22, color: _brandPurpleDark),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  /// Leaderboard row: rank badge, avatar, name, progress bar. Rank #1 is
  /// visually highlighted (gold gradient card + trophy) so the highest
  /// count reads clearly as "the leader" rather than just the top of a
  /// plain list.
  Widget _leaderboardRow({
    required int rank,
    required String name,
    required int count,
    required int maxCount,
    required Color color,
  }) {
    final isLeader = rank == 1;
    final barValue = maxCount == 0 ? 0.0 : count / maxCount;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: isLeader
            ? const LinearGradient(colors: [Color(0xFFFFF3D6), Color(0xFFFFE49A)])
            : null,
        color: isLeader ? null : AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: isLeader ? Border.all(color: AppColors.accentGold, width: 1.4) : null,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: isLeader
                ? const Icon(Icons.emoji_events, color: AppColors.accentGold, size: 24)
                : Text('$rank',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withOpacity(0.16),
            child: Text(_initials(name),
                style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isLeader ? 15.5 : 14.5,
                    fontWeight: FontWeight.w800,
                    color: isLeader ? const Color(0xFF8A6A00) : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LinearProgressIndicator(
                    value: barValue,
                    minHeight: 8,
                    backgroundColor: color.withOpacity(0.14),
                    valueColor: AlwaysStoppedAnimation<Color>(isLeader ? AppColors.accentGold : color),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text('$count',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: isLeader ? const Color(0xFF8A6A00) : color,
              )),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Interview Summary'),
        backgroundColor: _brandPurple,
        foregroundColor: Colors.white,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [_brandPurple, _brandPurpleDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
        ),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: AppScreenBackground(
        child: FutureBuilder<List<_InterviewerStat>>(
          future: _statsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return const EmptyState(
                  message: 'No interviews recorded yet', icon: Icons.record_voice_over_outlined);
            }

            final stats = snapshot.data!;
            final totalInterviews = stats.fold<int>(0, (sum, s) => sum + s.total);
            final totalRankHolders = stats.fold<int>(0, (sum, s) => sum + s.rankHolders);
            final maxTotal = stats.map((s) => s.total).reduce((a, b) => a > b ? a : b);

            final byRankHolders = [...stats]..sort((a, b) => b.rankHolders.compareTo(a.rankHolders));
            final rankHolderStats = byRankHolders.where((s) => s.rankHolders > 0).toList();
            final maxRankHolders =
                rankHolderStats.isEmpty ? 0 : rankHolderStats.map((s) => s.rankHolders).reduce((a, b) => a > b ? a : b);

            return RefreshIndicator(
              onRefresh: _refresh,
              child: LayoutBuilder(builder: (context, constraints) {
                final isWide = constraints.maxWidth > 900;
                final content = SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _summaryTile(
                            title: 'Total Interviews Taken',
                            value: '$totalInterviews',
                            icon: Icons.record_voice_over_outlined,
                            gradientColors: const [Color(0xFF8B5CF6), Color(0xFF6D3FC4)],
                          ),
                          const SizedBox(width: 12),
                          _summaryTile(
                            title: 'Interviewers',
                            value: '${stats.length}',
                            icon: Icons.groups_outlined,
                            gradientColors: const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                          ),
                          const SizedBox(width: 12),
                          _summaryTile(
                            title: 'Rank Holders Interviewed',
                            value: '$totalRankHolders',
                            icon: Icons.emoji_events_outlined,
                            gradientColors: const [Color(0xFFF59E0B), Color(0xFFB45309)],
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _sectionCard(
                        title: 'Interviews Taken By',
                        icon: Icons.leaderboard_outlined,
                        child: Column(
                          children: [
                            for (var i = 0; i < stats.length; i++)
                              _leaderboardRow(
                                rank: i + 1,
                                name: stats[i].name,
                                count: stats[i].total,
                                maxCount: maxTotal,
                                color: _paletteColor(i),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      _sectionCard(
                        title: 'Rank Holders Selected — Per Interviewer',
                        icon: Icons.military_tech_outlined,
                        child: rankHolderStats.isEmpty
                            ? const EmptyState(
                                message: 'No rank-holder students interviewed yet',
                                icon: Icons.military_tech_outlined)
                            : Column(
                                children: [
                                  for (var i = 0; i < rankHolderStats.length; i++)
                                    _leaderboardRow(
                                      rank: i + 1,
                                      name: rankHolderStats[i].name,
                                      count: rankHolderStats[i].rankHolders,
                                      maxCount: maxRankHolders,
                                      color: _paletteColor(i),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                );

                if (!isWide) return content;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: content,
                  ),
                );
              }),
            );
          },
        ),
      ),
    );
  }
}
