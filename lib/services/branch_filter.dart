import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// One branch the logged-in user can pick in a branch filter.
class BranchOption {
  final int id;
  final String name;

  const BranchOption(this.id, this.name);
}

/// UI-side branch filter helpers. The server's record rules (module
/// `rvg_branch_security`) already restrict what each user may see; this
/// lets a user who can see several branches narrow a screen to one.
///
/// Nothing here hard-codes the branch model: it is read from
/// `res.users.branch_ids`, and the branch field on each model is found
/// from `fields_get`.
class BranchFilter {
  BranchFilter._();

  /// Technical name of the branch model (e.g. `branch.master`), or null when
  /// `res.users` has no `branch_ids`.
  static Future<String?> branchModel(OdooClient client) async {
    try {
      final raw = await client.callKw({
        'model': 'res.users',
        'method': 'fields_get',
        'args': [],
        'kwargs': {
          'allfields': ['branch_ids'],
          'attributes': ['type', 'relation'],
        },
      });
      final f = (raw as Map)['branch_ids'];
      if (f is! Map) return null;
      return f['relation']?.toString();
    } catch (e) {
      print('branchModel failed: $e');
      return null;
    }
  }

  /// Branches the current user can see (record rules / access rights apply).
  static Future<List<BranchOption>> load(OdooClient client) async {
    try {
      final model = await branchModel(client);
      if (model == null) return [];
      final rows = await client.callKw({
        'model': model,
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [],
          'fields': ['display_name'],
          'order': 'display_name',
          'limit': 200,
        },
      });
      return [
        for (final r in rows as List)
          BranchOption(r['id'] as int, (r['display_name'] ?? 'Branch ${r['id']}').toString()),
      ];
    } catch (e) {
      print('Branch list failed: $e');
      return [];
    }
  }

  /// The stored many2one on [model] that points at the branch model, or
  /// null when the model has none (the filter then simply doesn't apply).
  static Future<String?> fieldOn(OdooClient client, String model, String branchModel) async {
    try {
      final raw = await client.callKw({
        'model': model,
        'method': 'fields_get',
        'args': [],
        'kwargs': {
          'attributes': ['type', 'relation', 'store'],
        },
      });
      final fields = raw as Map;
      final candidates = <String>[];
      fields.forEach((key, v) {
        if (v is Map &&
            v['type'] == 'many2one' &&
            v['relation'] == branchModel &&
            v['store'] != false) {
          candidates.add(key.toString());
        }
      });
      if (candidates.isEmpty) return null;
      return candidates.contains('branch_id') ? 'branch_id' : candidates.first;
    } catch (e) {
      print('branch field lookup failed for $model: $e');
      return null;
    }
  }
}

/// A horizontal row of chips: "All branches" plus one per branch. Renders
/// nothing when there is no choice to make (fewer than two branches).
class BranchChips extends StatelessWidget {
  final List<BranchOption> branches;
  final int? selectedId;
  final ValueChanged<int?> onChanged;

  const BranchChips({
    Key? key,
    required this.branches,
    required this.selectedId,
    required this.onChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (branches.length < 2) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.only(right: 8),
            child: Icon(Icons.account_tree_outlined, size: 18, color: AppColors.primaryDark),
          ),
          AppFilterChip(
            label: 'All branches',
            selected: selectedId == null,
            color: AppColors.primaryDark,
            onTap: () => onChanged(null),
          ),
          for (final b in branches)
            AppFilterChip(
              label: b.name,
              selected: selectedId == b.id,
              color: AppColors.primaryDark,
              onTap: () => onChanged(b.id),
            ),
        ],
      ),
    );
  }
}
