import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/claim_detail.dart';
import 'package:untitled/screens/claim_form.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/services/role_helper.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Claim Reimbursement (event travel), backed by the Odoo module
/// `rvg_claim_reimbursement` (model `rvg.claim.reimbursement`).
///
/// Students: file a claim and follow it (Draft > Submitted > Approved >
/// Paid, or Rejected). Claim staff also get an Approvals tab with every
/// student's claims; claim managers can approve, reject and mark paid.

const String kClaimModel = 'rvg.claim.reimbursement';
const String kClaimModule = 'rvg_claim_reimbursement';

const Map<String, String> kClaimStateLabels = {
  'draft': 'Draft',
  'submitted': 'Submitted',
  'approved': 'Approved',
  'paid': 'Paid',
  'rejected': 'Rejected',
};

Color claimStateColor(String state) {
  switch (state) {
    case 'submitted':
      return AppColors.info;
    case 'approved':
      return const Color(0xFF2B5278);
    case 'paid':
      return AppColors.success;
    case 'rejected':
      return AppColors.danger;
    default:
      return AppColors.textSecondary;
  }
}

/// "₹ 1,250.00" from an amount and a `currency_id` many2one.
String claimMoney(dynamic amount, dynamic currency) {
  final v = amount is num ? amount.toDouble() : 0.0;
  final code = odooText(currency).toUpperCase();
  final symbol = (code.isEmpty || code == 'INR') ? '₹' : '$code ';
  return '$symbol${NumberFormat('#,##0.00').format(v)}';
}

/// What the current status means for the student who filed the claim.
String claimStatusMessage(String state) {
  switch (state) {
    case 'draft':
      return 'Not submitted yet — open it to submit.';
    case 'submitted':
      return 'Waiting for the office to review.';
    case 'approved':
      return 'Approved — payment is pending.';
    case 'paid':
      return 'Paid to your bank account.';
    case 'rejected':
      return 'Rejected by the office.';
    default:
      return '';
  }
}

/// Submitted → Approved → Paid, with the steps reached so far filled in.
/// A rejected claim ends at a red "Rejected" step; a draft has none filled.
class ClaimProgress extends StatelessWidget {
  final String state;

  const ClaimProgress({Key? key, required this.state}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final rejected = state == 'rejected';
    final steps = rejected ? const ['Submitted', 'Rejected'] : const ['Submitted', 'Approved', 'Paid'];
    final reached = switch (state) {
      'submitted' => 1,
      'approved' => 2,
      'paid' => 3,
      'rejected' => 2,
      _ => 0,
    };

    Color colorFor(int i) {
      if (i >= reached) return AppColors.divider;
      if (rejected && i == 1) return AppColors.danger;
      return AppColors.success;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 3,
                margin: const EdgeInsets.only(top: 9),
                color: colorFor(i),
              ),
            ),
          Column(
            children: [
              Container(
                width: 21,
                height: 21,
                decoration: BoxDecoration(color: colorFor(i), shape: BoxShape.circle),
                child: Icon(
                  rejected && i == 1 && i < reached ? Icons.close : Icons.check,
                  size: 13,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                steps[i],
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: i < reached ? FontWeight.w800 : FontWeight.w600,
                  color: i < reached ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Entry screen: My Claims (everyone) + Approvals (claim staff).
class ClaimReimbursementScreen extends StatefulWidget {
  final OdooClient client;

  const ClaimReimbursementScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<ClaimReimbursementScreen> createState() => _ClaimReimbursementScreenState();
}

class _Access {
  final bool staff;
  final bool manager;

  const _Access(this.staff, this.manager);
}

class _ClaimReimbursementScreenState extends State<ClaimReimbursementScreen> {
  late Future<_Access> _access;
  int _reload = 0; // bumped to make the lists refetch

  @override
  void initState() {
    super.initState();
    _access = _loadAccess();
  }

  Future<_Access> _loadAccess() async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return const _Access(false, false);
    final results = await Future.wait([
      RoleHelper.checkInGroupsForModule(
          widget.client, userId, kClaimModule, ['group_claim_user']),
      RoleHelper.checkInGroupsForModule(
          widget.client, userId, kClaimModule, ['group_claim_manager']),
    ]);
    return _Access(results[0] || results[1], results[1]);
  }

  Future<void> _newClaim() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ClaimFormScreen(client: widget.client)),
    );
    if (changed == true && mounted) setState(() => _reload++);
  }

  Future<void> _openDetail(int id, _Access access) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ClaimDetailScreen(
          client: widget.client,
          claimId: id,
          isStaff: access.staff,
          isManager: access.manager,
        ),
      ),
    );
    if (changed == true && mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Access>(
      future: _access,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(title: const Text('Claim Reimbursement')),
            body: const AppScreenBackground(child: LoadingView()),
          );
        }
        final access = snap.data ?? const _Access(false, false);

        return DefaultTabController(
          length: access.staff ? 2 : 1,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Claim Reimbursement'),
              bottom: access.staff
                  ? const TabBar(
                      indicatorColor: Colors.white,
                      indicatorWeight: 3,
                      labelColor: Colors.white,
                      unselectedLabelColor: Colors.white70,
                      tabs: [Tab(text: 'My Claims'), Tab(text: 'Approvals')],
                    )
                  : null,
            ),
            body: AppScreenBackground(
              child: access.staff
                  ? TabBarView(
                      children: [
                        _ClaimList(
                          key: ValueKey('mine$_reload'),
                          client: widget.client,
                          allClaims: false,
                          onOpen: (id) => _openDetail(id, access),
                        ),
                        _ClaimList(
                          key: ValueKey('all$_reload'),
                          client: widget.client,
                          allClaims: true,
                          onOpen: (id) => _openDetail(id, access),
                        ),
                      ],
                    )
                  : _ClaimList(
                      key: ValueKey('mine$_reload'),
                      client: widget.client,
                      allClaims: false,
                      onOpen: (id) => _openDetail(id, access),
                    ),
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: _newClaim,
              icon: const Icon(Icons.add),
              label: const Text('New Claim'),
            ),
          ),
        );
      },
    );
  }
}

class _ClaimList extends StatefulWidget {
  final OdooClient client;
  final bool allClaims;
  final void Function(int id) onOpen;

  const _ClaimList({
    Key? key,
    required this.client,
    required this.allClaims,
    required this.onOpen,
  }) : super(key: key);

  @override
  State<_ClaimList> createState() => _ClaimListState();
}

class _ClaimListState extends State<_ClaimList> {
  late Future<List<Map<String, dynamic>>> _future;
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _state = 'all';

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

  Future<List<Map<String, dynamic>>> _load() async {
    final userId = widget.client.sessionId?.userId;
    final rows = await widget.client.callKw({
      'model': kClaimModel,
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': widget.allClaims
            ? []
            : [
                ['create_uid', '=', userId]
              ],
        'fields': [
          'name',
          'state',
          'student_name',
          'student_uid',
          'hostel_name',
          'event_name',
          'event_date',
          'claim_amount',
          'currency_id',
          'reject_reason',
          'payment_reference',
        ],
        'order': 'id desc',
        'limit': 500,
      },
    });
    return List<Map<String, dynamic>>.from(
        (rows as List).map((e) => Map<String, dynamic>.from(e as Map)));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading claims...');
        }
        if (snap.hasError) {
          return ErrorView(
            message: 'Claims are not available. Ask the office to install '
                '"Claim Reimbursement" in Odoo and give you access.\n\n${odooError(snap.error)}',
          );
        }
        final all = snap.data!;
        final counts = <String, int>{};
        final amounts = <String, double>{};
        for (final r in all) {
          final s = odooText(r['state']);
          counts[s] = (counts[s] ?? 0) + 1;
          amounts[s] = (amounts[s] ?? 0) + ((r['claim_amount'] as num?)?.toDouble() ?? 0);
        }
        final rows = all.where((r) {
          if (_state != 'all' && odooText(r['state']) != _state) return false;
          if (_query.isEmpty) return true;
          return odooText(r['name']).toLowerCase().contains(_query) ||
              odooText(r['student_name']).toLowerCase().contains(_query) ||
              odooText(r['student_uid']).toLowerCase().contains(_query) ||
              odooText(r['event_name']).toLowerCase().contains(_query);
        }).toList();

        return RefreshIndicator(
          onRefresh: () async {
            setState(() => _future = _load());
            await _future;
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              if (widget.allClaims || all.isNotEmpty) _summary(counts, amounts),
              if (widget.allClaims || all.isNotEmpty) const SizedBox(height: 10),
              if (widget.allClaims)
                TextField(
                  controller: _search,
                  decoration: InputDecoration(
                    hintText: 'Search claim, student, UID or event',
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
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    AppFilterChip(
                      label: 'All (${all.length})',
                      selected: _state == 'all',
                      onTap: () => setState(() => _state = 'all'),
                    ),
                    for (final s in kClaimStateLabels.keys)
                      if ((counts[s] ?? 0) > 0)
                        AppFilterChip(
                          label: '${kClaimStateLabels[s]} (${counts[s]})',
                          selected: _state == s,
                          color: claimStateColor(s),
                          onTap: () => setState(() => _state = s),
                        ),
                  ],
                ),
              ),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: EmptyState(
                    message: widget.allClaims
                        ? 'No claims match.'
                        : 'You have not filed any claims yet.\nTap "New Claim" to start.',
                    icon: Icons.request_quote_outlined,
                  ),
                )
              else
                for (final r in rows) _card(r),
            ],
          ),
        );
      },
    );
  }

  /// Pending work for the office at a glance.
  Widget _summary(Map<String, int> counts, Map<String, double> amounts) {
    Widget tile(String label, String state, IconData icon) {
      final color = claimStateColor(state);
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _state = state),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withOpacity(0.30)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(height: 6),
                Text('${counts[state] ?? 0}',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color)),
                Text(label,
                    style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary)),
                Text('₹${NumberFormat('#,##0').format(amounts[state] ?? 0)}',
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        // The office sees its pending work; a student sees where their
        // money is.
        tile(widget.allClaims ? 'To review' : 'Under review', 'submitted',
            Icons.hourglass_bottom_outlined),
        const SizedBox(width: 8),
        tile(widget.allClaims ? 'To pay' : 'Approved', 'approved', Icons.payments_outlined),
        const SizedBox(width: 8),
        tile('Paid', 'paid', Icons.verified_outlined),
        if (!widget.allClaims && (counts['rejected'] ?? 0) > 0) ...[
          const SizedBox(width: 8),
          tile('Rejected', 'rejected', Icons.cancel_outlined),
        ],
      ],
    );
  }

  Widget _card(Map<String, dynamic> r) {
    final state = odooText(r['state']);
    final date = DateTime.tryParse(odooText(r['event_date']));
    return AppCard(
      margin: const EdgeInsets.only(top: 10),
      onTap: () => widget.onOpen(r['id'] as int),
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
                      child: Text(odooText(r['event_name']),
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary)),
                    ),
                    StatusPill(
                      label: kClaimStateLabels[state] ?? state,
                      color: claimStateColor(state),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${odooText(r['name'])}'
                  '${date == null ? '' : ' · ${DateFormat('d MMM yyyy').format(date)}'}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                if (widget.allClaims)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${odooText(r['student_name'])} (${odooText(r['student_uid'])})'
                      '${odooHas(r['hostel_name']) ? ' · ${odooText(r['hostel_name'])}' : ''}',
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary),
                    ),
                  ),
                const SizedBox(height: 6),
                Text(claimMoney(r['claim_amount'], r['currency_id']),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.primaryDark)),
                if (!widget.allClaims) ...[
                  const SizedBox(height: 10),
                  ClaimProgress(state: state),
                  const SizedBox(height: 6),
                  Text(
                    state == 'rejected' && odooHas(r['reject_reason'])
                        ? 'Rejected: ${odooText(r['reject_reason'])}'
                        : state == 'paid' && odooHas(r['payment_reference'])
                            ? 'Paid · Ref ${odooText(r['payment_reference'])}'
                            : claimStatusMessage(state),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: claimStateColor(state)),
                  ),
                ],
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
        ],
      ),
    );
  }
}
