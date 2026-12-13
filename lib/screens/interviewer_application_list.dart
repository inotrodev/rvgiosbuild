import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/interview_sheet.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Filtered list of `student.application` records for one Interviewer
/// Dashboard tile. Unlike the admin dashboard's list, each row here opens
/// straight into the [InterviewSheetScreen] for that application. Includes
/// an on-device search bar (name / form no / hostel / mobile) since a tile
/// like "Total Submitted Forms" can return hundreds of records.
class InterviewerApplicationList extends StatefulWidget {
  final OdooClient client;
  final String title;
  final List<dynamic> domain;

  const InterviewerApplicationList({
    Key? key,
    required this.client,
    required this.title,
    required this.domain,
  }) : super(key: key);

  @override
  State<InterviewerApplicationList> createState() => _InterviewerApplicationListState();
}

class _InterviewerApplicationListState extends State<InterviewerApplicationList> {
  // Same violet family as the Interviewer Dashboard, so this list reads
  // as part of the same themed flow rather than a plain generic list.
  static const Color _brandPurple = Color(0xFF8B5CF6);
  static const Color _brandPurpleDark = Color(0xFF6D3FC4);

  late Future<List<dynamic>> _records;
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _records = _fetchRecords();
    _searchController.addListener(() {
      setState(() => _query = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<dynamic>> _fetchRecords() async {
    try {
      final response = await widget.client.callKw({
        'model': 'student.application',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': widget.domain,
          'fields': [
            'id',
            'form_no',
            'name',
            'middle_name',
            'last_name',
            'mobile_no',
            'hostel_name',
            'state',
          ],
          'order': 'id desc',
          'limit': 2000,
        },
      });
      return response;
    } catch (e) {
      print('Error fetching interviewer applications: $e');
      return [];
    }
  }

  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  String _fullName(dynamic r) {
    final parts = [_val(r['name']), _val(r['middle_name']), _val(r['last_name'])]
        .where((p) => p.isNotEmpty);
    return parts.isEmpty ? 'Unknown' : parts.join(' ');
  }

  String _initials(String name) {
    if (name.isEmpty) return '?';
    final parts = name.trim().split(RegExp(r'\s+'));
    final first = parts.first.isNotEmpty ? parts.first[0] : '';
    final last = parts.length > 1 && parts.last.isNotEmpty ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }

  List<dynamic> _filter(List<dynamic> records) {
    if (_query.isEmpty) return records;
    return records.where((r) {
      final haystack = [
        _fullName(r),
        _val(r['form_no']),
        _val(r['hostel_name']),
        _val(r['mobile_no']),
      ].join(' ').toLowerCase();
      return haystack.contains(_query);
    }).toList();
  }

  Widget _buildSearchBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: _brandPurple.withOpacity(0.14), blurRadius: 14, offset: const Offset(0, 6)),
        ],
      ),
      child: TextField(
        controller: _searchController,
        style: const TextStyle(fontSize: 15),
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search by name, form no, hostel or mobile',
          hintStyle: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
          prefixIcon: const Icon(Icons.search, color: _brandPurple, size: 22),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close, size: 18, color: AppColors.textSecondary),
                  onPressed: () => _searchController.clear(),
                ),
          filled: false,
          contentPadding: const EdgeInsets.symmetric(vertical: 16),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
        ),
      ),
    );
  }

  /// Small colour-coded icon badge for one field row — a more vivid
  /// alternative to a plain grey icon, and distinct per field type so a
  /// row of details reads as colourful rather than a flat list.
  Widget _coloredDetailRow({
    required IconData icon,
    required Color color,
    required String label,
    required String value,
  }) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withOpacity(0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 70,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(dynamic r) {
    final name = _fullName(r).toUpperCase();
    final state = _val(r['state']);
    final color = AppColors.statusColor(state);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: _brandPurple.withOpacity(0.10), blurRadius: 16, offset: const Offset(0, 8)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => InterviewSheetScreen(
                  client: widget.client,
                  applicationId: r['id'] as int,
                ),
              ),
            );
          },
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Coloured highlighter strip — a quick-glance status
                // indicator down the left edge of the card.
                Container(width: 6, color: color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 16, 16, 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [color, color.withOpacity(0.7)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(color: color.withOpacity(0.35), blurRadius: 10, offset: const Offset(0, 5)),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(_initials(name),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                    letterSpacing: 0.2),
                              ),
                              if (state.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: StatusPill(label: state, color: color),
                                ),
                              ],
                              const SizedBox(height: 10),
                              _coloredDetailRow(
                                icon: Icons.numbers_outlined,
                                color: _brandPurpleDark,
                                label: 'Form No',
                                value: _val(r['form_no']),
                              ),
                              _coloredDetailRow(
                                icon: Icons.apartment_outlined,
                                color: _brandPurple,
                                label: 'Hostel',
                                value: _val(r['hostel_name']),
                              ),
                              _coloredDetailRow(
                                icon: Icons.phone_outlined,
                                color: AppColors.success,
                                label: 'Mobile',
                                value: _val(r['mobile_no']),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.chevron_right, color: _brandPurple.withOpacity(0.6), size: 26),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        backgroundColor: _brandPurple,
        foregroundColor: Colors.white,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [_brandPurple, _brandPurpleDark],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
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
                  message: 'No applications match this filter', icon: Icons.assignment_outlined);
            }

            final records = snapshot.data!;
            final filtered = _filter(records);

            return Column(
              children: [
                _buildSearchBar(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: _brandPurple.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.people_alt_outlined, size: 15, color: _brandPurpleDark),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _query.isEmpty
                            ? '${records.length} applications'
                            : '${filtered.length} of ${records.length} applications',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w800, color: _brandPurpleDark),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? const EmptyState(
                          message: 'No applications match your search',
                          icon: Icons.search_off_outlined)
                      : ListView.builder(
                          padding: const EdgeInsets.only(top: 6, bottom: 24),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) => _buildCard(filtered[index]),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
