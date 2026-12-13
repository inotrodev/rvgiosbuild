import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// One labelled line on a [ManagementRecordList] card.
class RecordRow {
  final IconData icon;
  final String label;
  final String value;

  const RecordRow(this.icon, this.label, this.value);
}

/// A searchable, filtered list used as the drill-down target of every
/// Management dashboard/report tile. Each dashboard supplies the model,
/// domain and fields plus small builders describing how a record is
/// shown, so one screen serves complaints, leave, memberships, rooms and
/// students alike.
class ManagementRecordList extends StatefulWidget {
  final OdooClient client;
  final String title;
  final String model;
  final List<dynamic> domain;
  final List<String> fields;
  final String order;

  /// Card heading for a record.
  final String Function(Map<String, dynamic> r) titleOf;

  /// Labelled detail lines (blank values are hidden automatically).
  final List<RecordRow> Function(Map<String, dynamic> r) rowsOf;

  /// Optional status pill text.
  final String Function(Map<String, dynamic> r)? badgeOf;

  /// Makes each card tappable when provided.
  final void Function(BuildContext context, Map<String, dynamic> r)? onTap;

  const ManagementRecordList({
    Key? key,
    required this.client,
    required this.title,
    required this.model,
    required this.domain,
    required this.fields,
    required this.titleOf,
    required this.rowsOf,
    this.badgeOf,
    this.onTap,
    this.order = 'id desc',
  }) : super(key: key);

  @override
  State<ManagementRecordList> createState() => _ManagementRecordListState();
}

class _ManagementRecordListState extends State<ManagementRecordList> {
  late Future<List<Map<String, dynamic>>> _future;
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _future = _fetch();
    _search.addListener(() {
      setState(() => _query = _search.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _fetch() async {
    final response = await widget.client.callKw({
      'model': widget.model,
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'context': {'bin_size': true},
        'domain': widget.domain,
        'fields': widget.fields,
        'order': widget.order,
        'limit': 2000,
      },
    });
    return List<Map<String, dynamic>>.from(
        (response as List).map((e) => Map<String, dynamic>.from(e as Map)));
  }

  bool _matches(Map<String, dynamic> r) {
    if (_query.isEmpty) return true;
    if (widget.titleOf(r).toLowerCase().contains(_query)) return true;
    return widget.rowsOf(r).any((row) => row.value.toLowerCase().contains(_query));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: AppScreenBackground(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${friendlyError(snapshot.error)}');
            }

            final all = snapshot.data ?? [];
            if (all.isEmpty) {
              return const EmptyState(
                  message: 'No records match this filter', icon: Icons.inbox_outlined);
            }
            final records = all.where(_matches).toList();

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      hintText: 'Search',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: _search.clear,
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${records.length} record${records.length == 1 ? '' : 's'}',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary),
                    ),
                  ),
                ),
                Expanded(
                  child: records.isEmpty
                      ? const EmptyState(
                          message: 'Nothing matches your search', icon: Icons.search_off_outlined)
                      : ListView.builder(
                          padding: const EdgeInsets.only(top: 6, bottom: 24),
                          itemCount: records.length,
                          itemBuilder: (context, i) => _buildCard(records[i]),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> r) {
    final badge = widget.badgeOf?.call(r) ?? '';
    final title = widget.titleOf(r);
    final rows = widget.rowsOf(r).where((row) => row.value.isNotEmpty).toList();

    return AppCard(
      onTap: widget.onTap == null ? null : () => widget.onTap!(context, r),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title.isEmpty ? 'Record #${r['id']}' : title,
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary),
                      ),
                    ),
                    if (badge.isNotEmpty) StatusPill(label: badge),
                  ],
                ),
                if (rows.isNotEmpty) const SizedBox(height: 6),
                for (final row in rows)
                  DetailRow(icon: row.icon, label: row.label, value: row.value),
              ],
            ),
          ),
          if (widget.onTap != null)
            const Padding(
              padding: EdgeInsets.only(left: 6, top: 2),
              child: Icon(Icons.chevron_right, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }
}
