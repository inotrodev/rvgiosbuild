import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/management_widgets.dart';
import 'package:untitled/services/branch_filter.dart';
import 'package:untitled/services/odoo_format.dart';

/// Data-driven analytics for the ERP report dashboards.
///
/// Tiles replicate the Odoo `is.dashboard` tile configurations exactly: each
/// tile is described with the same conditions Odoo shows (field label,
/// operator, value) and the engine resolves those labels to real fields and
/// selection keys using `fields_get`, so no technical names have to be
/// guessed. Dashboards with no known tile configuration fall back to
/// discovering relevant fields automatically.

// ---------------------------------------------------------------------
// Field metadata
// ---------------------------------------------------------------------

class FieldInfo {
  final String name;
  final String label;
  final String type;
  final List<List<String>> selection;
  final bool sortable;
  final String? relation;

  const FieldInfo({
    required this.name,
    required this.label,
    required this.type,
    required this.selection,
    required this.sortable,
    this.relation,
  });

  bool get isDate => type == 'date' || type == 'datetime';

  /// Readable label for a raw `read_group` value of this field.
  String labelFor(dynamic raw) {
    if (type == 'boolean') return raw == true ? 'Yes' : 'No';
    if (raw == null || raw == false) return 'Not set';
    if (type == 'selection') {
      for (final s in selection) {
        if (s.isNotEmpty && s[0] == raw.toString()) return s.length > 1 ? s[1] : s[0];
      }
    }
    final t = odooText(raw);
    return t.isEmpty ? 'Not set' : t;
  }

  /// Resolves a value as written in Odoo's UI (a label, possibly truncated)
  /// to its stored selection key: exact key, exact label, label prefix,
  /// then label substring. Null when nothing matches.
  String? resolveSelection(String value) {
    final v = value.trim().toLowerCase();
    for (final s in selection) {
      if (s[0].toLowerCase() == v) return s[0];
    }
    for (final s in selection) {
      if (s.length > 1 && s[1].toLowerCase() == v) return s[0];
    }
    for (final s in selection) {
      if (s.length > 1 && s[1].toLowerCase().startsWith(v)) return s[0];
    }
    for (final s in selection) {
      if (s.length > 1 && s[1].toLowerCase().contains(v)) return s[0];
    }
    return null;
  }
}

// ---------------------------------------------------------------------
// Condition DSL (mirrors Odoo's domain editor)
// ---------------------------------------------------------------------

abstract class Cond {
  const Cond();
  Future<List<dynamic>> toDomain(DashEngine e, String model);
}

/// One rule. [field] is a technical name or the label shown in Odoo.
/// Operators: `=`, `!=`, `set`, `notset`, `contains`. With [literal] the
/// value is sent as-is instead of being matched against selection labels.
class C extends Cond {
  final String field;
  final String op;
  final dynamic value;
  final bool literal;

  const C(this.field, this.op, [this.value, this.literal = false]);

  /// Rule whose value is passed through untouched (e.g. psdc_completed = 'YES').
  const C.lit(this.field, this.op, this.value)
      : literal = true;

  @override
  Future<List<dynamic>> toDomain(DashEngine e, String model) async {
    final meta = await e.meta(model);
    final isPath = field.contains('.');
    final f = isPath ? null : e.findField(meta, field);
    if (!isPath && f == null) {
      throw StateError('Field "$field" not found on $model');
    }
    final name = isPath ? field : f!.name;

    switch (op) {
      case 'set':
        return [
          [name, '!=', false]
        ];
      case 'notset':
        return [
          [name, '=', false]
        ];
      case 'contains':
        return [
          [name, 'ilike', value]
        ];
    }

    // '=' / '!='
    dynamic v = value;
    if (!literal && f != null) {
      if (f.type == 'selection' && value is String) {
        v = f.resolveSelection(value) ?? value;
      } else if (f.type == 'many2one' && value is String) {
        // Names in the UI can be truncated — match by substring.
        return [
          [name, op == '=' ? 'ilike' : 'not ilike', value]
        ];
      }
    }
    return [
      [name, op, v]
    ];
  }
}

List<dynamic> _joinDomains(List<List<dynamic>> parts, String operator) {
  final nonEmpty = parts.where((p) => p.isNotEmpty).toList();
  if (nonEmpty.isEmpty) return [];
  if (nonEmpty.length == 1) return nonEmpty.first;
  return [
    for (var i = 0; i < nonEmpty.length - 1; i++) operator,
    for (final p in nonEmpty) ...p,
  ];
}

class AllOf extends Cond {
  final List<Cond> items;
  const AllOf(this.items);

  @override
  Future<List<dynamic>> toDomain(DashEngine e, String model) async =>
      _joinDomains([for (final c in items) await c.toDomain(e, model)], '&');
}

class AnyOf extends Cond {
  final List<Cond> items;
  const AnyOf(this.items);

  @override
  Future<List<dynamic>> toDomain(DashEngine e, String model) async =>
      _joinDomains([for (final c in items) await c.toDomain(e, model)], '|');
}

// ---------------------------------------------------------------------
// Results
// ---------------------------------------------------------------------

class DashKpi {
  final String label;
  final num value;
  final String model;
  final List<dynamic> domain;
  final IconData icon;
  final Color color;
  final bool drillable;

  const DashKpi(this.label, this.value, this.model, this.domain, this.icon, this.color,
      {this.drillable = true});

  int get count => value.round();
}

/// A done / not-done progress tracker.
class DashTracker {
  final String label;
  final int done;
  final int total;
  final String model;
  final List<dynamic> doneDomain;
  final List<dynamic> restDomain;
  final Color color;

  const DashTracker(this.label, this.done, this.total, this.model, this.doneDomain,
      this.restDomain, this.color);

  int get pending => (total - done).clamp(0, total);
  double get ratio => total == 0 ? 0 : done / total;
}

class DashCategory {
  final String title;
  final String model;
  final List<GroupBucket> buckets;

  const DashCategory(this.title, this.model, this.buckets);
}

class DashTrend {
  final String title;
  final List<MapEntry<String, int>> points;

  const DashTrend(this.title, this.points);
}

/// A stacked comparison: categories on the x axis, one stack per series.
class DashStack {
  final String title;
  final List<String> categories;
  final List<String> series;
  final List<List<int>> values; // values[series][category]

  const DashStack(this.title, this.categories, this.series, this.values);
}

class DashData {
  final String model;
  final List<dynamic> baseDomain;
  final num heroValue;
  final double? heroRatio;
  final String? heroRatioLabel;
  final int total; // size of the analysed population (for KPI share bars)
  final List<DashKpi> kpis;
  final List<DashTracker> trackers;
  final List<DashCategory> categories;
  final List<DashTrend> trends;
  final List<DashStack> stacks;
  final List<String> notes;

  const DashData({
    required this.model,
    required this.baseDomain,
    required this.heroValue,
    required this.heroRatio,
    required this.heroRatioLabel,
    required this.total,
    required this.kpis,
    required this.trackers,
    required this.categories,
    required this.trends,
    required this.stacks,
    required this.notes,
  });
}

// ---------------------------------------------------------------------
// Specs
// ---------------------------------------------------------------------

enum TileKind { count, sum, combine }

/// A KPI tile as configured in Odoo.
class TileSpec {
  final String label;
  final TileKind kind;

  /// Technical model name, or its display name (e.g. "Donor List").
  final String? model;
  final Cond? cond;

  /// For [TileKind.sum]: the measure field's label.
  final String? measure;

  /// For [TileKind.combine]: labels of earlier tiles to add together.
  final List<String> parts;
  final Color color;
  final IconData icon;

  const TileSpec.count(this.label, this.color,
      {this.model, this.cond, this.icon = Icons.groups_outlined})
      : kind = TileKind.count,
        measure = null,
        parts = const [];

  const TileSpec.sum(this.label, this.color, this.measure,
      {this.model, this.cond, this.icon = Icons.event_seat_outlined})
      : kind = TileKind.sum,
        parts = const [];

  const TileSpec.combine(this.label, this.color, this.parts,
      {this.icon = Icons.groups_outlined})
      : kind = TileKind.combine,
        model = null,
        cond = null,
        measure = null;
}

/// A chart as configured in Odoo (count or sum, grouped by one field).
class ChartSpec {
  final String title;
  final String? model;
  final Cond? cond;
  final String groupBy;

  /// Fallback labels tried when [groupBy] is ambiguous or missing.
  final List<String> groupByFallbacks;

  /// Measure label for a sum; null = record count.
  final String? measure;

  const ChartSpec(this.title, this.groupBy,
      {this.model, this.cond, this.measure, this.groupByFallbacks = const []});
}

/// A done-of-total tracker built from two already-computed tiles.
class TrackerSpec {
  final String label;
  final String doneTile;
  final String totalTile;
  final Color color;

  const TrackerSpec(this.label, this.doneTile, this.totalTile, this.color);
}

class DashSpec {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> gradient;

  final String? model;
  final List<String> modelHints;

  /// Population the auto analytics (standard charts, trends) run over.
  final Cond? baseCond;

  /// Hero banner: the headline tile, and optionally a ring showing
  /// `numerator tile / headline tile`.
  final String headlineLabel;
  final String? headlineTile;
  final String? ringTile;

  /// Denominator tile for the ring (defaults to the headline tile).
  final String? ringOfTile;
  final String? ringLabel;

  final List<TileSpec> tiles;
  final List<ChartSpec> charts;
  final List<TrackerSpec> trackers;

  /// Auto-discovery (used where no tile configuration is known).
  final List<String> patterns;
  final bool standardStudentCharts;
  final bool autoPick;
  final bool matrix;

  const DashSpec({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradient,
    this.model,
    this.modelHints = const [],
    this.baseCond,
    this.headlineLabel = 'Total',
    this.headlineTile,
    this.ringTile,
    this.ringOfTile,
    this.ringLabel,
    this.tiles = const [],
    this.charts = const [],
    this.trackers = const [],
    this.patterns = const [],
    this.standardStudentCharts = false,
    this.autoPick = false,
    this.matrix = false,
  });
}

// ---------------------------------------------------------------------
// Engine
// ---------------------------------------------------------------------

class DashEngine {
  final OdooClient client;

  /// When set, every query is narrowed to this branch on models that have
  /// a stored branch field (others are listed in a note).
  final int? branchId;

  final Map<String, Map<String, FieldInfo>> _meta = {};
  final Map<String, String> _modelByName = {};
  String? _branchModel;
  bool _branchModelLoaded = false;
  final Map<String, String?> _branchFieldByModel = {};
  final Set<String> _unscopedModels = {};

  DashEngine(this.client, {this.branchId});

  /// Narrows [domain] to the selected branch. The result stays a single
  /// prefix-notation expression so it can be negated or combined safely.
  Future<List<dynamic>> _scope(String model, List<dynamic> domain) async {
    if (branchId == null) return domain;
    if (!_branchModelLoaded) {
      _branchModel = await BranchFilter.branchModel(client);
      _branchModelLoaded = true;
    }
    final bm = _branchModel;
    if (bm == null) return domain;
    if (!_branchFieldByModel.containsKey(model)) {
      _branchFieldByModel[model] = await BranchFilter.fieldOn(client, model, bm);
    }
    final field = _branchFieldByModel[model];
    if (field == null) {
      _unscopedModels.add(model);
      return domain;
    }
    final leaf = [field, '=', branchId];
    return domain.isEmpty ? [leaf] : ['&', leaf, ...domain];
  }

  static const List<IconData> _icons = [
    Icons.groups_outlined,
    Icons.verified_outlined,
    Icons.hourglass_bottom_outlined,
    Icons.flag_outlined,
    Icons.star_outline,
    Icons.insights_outlined,
    Icons.category_outlined,
    Icons.bolt_outlined,
  ];

  IconData _icon(int i) => _icons[i % _icons.length];

  // ---- metadata ---------------------------------------------------------

  Future<Map<String, FieldInfo>> meta(String model) async {
    final cached = _meta[model];
    if (cached != null) return cached;

    final raw = await client.callKw({
      'model': model,
      'method': 'fields_get',
      'args': [],
      'kwargs': {
        'attributes': ['type', 'string', 'selection', 'sortable', 'relation'],
      },
    });

    final out = <String, FieldInfo>{};
    (raw as Map).forEach((key, v) {
      final m = v as Map;
      final selection = <List<String>>[];
      final sel = m['selection'];
      if (sel is List) {
        for (final s in sel) {
          if (s is List && s.isNotEmpty) {
            selection.add([s[0].toString(), s.length > 1 ? s[1].toString() : s[0].toString()]);
          }
        }
      }
      out[key.toString()] = FieldInfo(
        name: key.toString(),
        label: (m['string'] ?? key).toString(),
        type: (m['type'] ?? '').toString(),
        selection: selection,
        sortable: m['sortable'] == true,
        relation: m['relation']?.toString(),
      );
    });
    _meta[model] = out;
    return out;
  }

  /// A field by technical name, else by the label Odoo shows.
  FieldInfo? findField(Map<String, FieldInfo> meta, String key, {bool preferNonBoolean = false}) {
    final byName = meta[key];
    if (byName != null) return byName;
    final k = key.trim().toLowerCase();
    final matches = meta.values.where((f) => f.label.toLowerCase() == k).toList();
    if (matches.isEmpty) return null;
    if (preferNonBoolean) {
      final nb = matches.where((f) => f.type != 'boolean').toList();
      if (nb.isNotEmpty) return nb.first;
    }
    return matches.first;
  }

  /// Technical model name from either a technical name or a display name
  /// such as "Donor List" (looked up through `ir.model`).
  Future<String?> resolveModel(String nameOrModel) async {
    final cached = _modelByName[nameOrModel];
    if (cached != null) return cached;

    try {
      final rows = await client.callKw({
        'model': 'ir.model',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            '|',
            ['model', '=', nameOrModel],
            ['name', 'ilike', nameOrModel],
          ],
          'fields': ['model', 'name'],
          'limit': 20,
        },
      });
      final list = rows as List;
      if (list.isEmpty) return null;
      String? pick;
      for (final r in list) {
        if (r['model'].toString() == nameOrModel) pick = nameOrModel;
      }
      if (pick == null) {
        for (final r in list) {
          if (r['name'].toString().toLowerCase() == nameOrModel.toLowerCase()) {
            pick = r['model'].toString();
            break;
          }
        }
      }
      pick ??= list.first['model'].toString();
      _modelByName[nameOrModel] = pick;
      return pick;
    } catch (e) {
      print('resolveModel($nameOrModel) failed: $e');
      return null;
    }
  }

  // ---- queries ----------------------------------------------------------

  Future<int> count(String model, List<dynamic> domain) => fetchCount(client, model, domain);

  Future<double> sum(String model, FieldInfo measure, List<dynamic> domain) async {
    final rows = await client.callKw({
      'model': model,
      'method': 'read_group',
      'args': [],
      'kwargs': {
        'domain': domain,
        'fields': ['${measure.name}:sum'],
        'groupby': [],
        'lazy': false,
      },
    });
    final list = rows as List;
    if (list.isEmpty) return 0;
    final v = list.first[measure.name];
    return v is num ? v.toDouble() : 0;
  }

  Future<List<GroupBucket>> groups(String model, FieldInfo f, List<dynamic> domain,
      {int maxGroups = 25, FieldInfo? sumOf}) async {
    final rows = await client.callKw({
      'model': model,
      'method': 'read_group',
      'args': [],
      'kwargs': {
        'domain': domain,
        'fields': [sumOf != null ? '${sumOf.name}:sum' : f.name],
        'groupby': [f.name],
        'lazy': false,
        'limit': maxGroups + 1,
      },
    });
    final list = rows as List;
    if (list.length > maxGroups) return [];

    final buckets = <GroupBucket>[];
    for (final r in list) {
      final value = sumOf != null
          ? ((r[sumOf.name] ?? 0) as num).round()
          : ((r['__count'] ?? 0) as num).toInt();
      buckets.add(GroupBucket(
          f.labelFor(r[f.name]), value, List<dynamic>.from(r['__domain'] ?? domain)));
    }
    buckets.sort((a, b) => b.count.compareTo(a.count));
    return buckets;
  }

  Future<List<MapEntry<String, int>>> trend(String model, FieldInfo f, List<dynamic> domain,
      {int months = 12}) async {
    final rows = await client.callKw({
      'model': model,
      'method': 'read_group',
      'args': [],
      'kwargs': {
        'domain': [
          ...domain,
          [f.name, '!=', false],
        ],
        'fields': [f.name],
        'groupby': ['${f.name}:month'],
        'lazy': false,
      },
    });
    final pts = <MapEntry<String, int>>[];
    for (final r in rows as List) {
      final label = odooText(r['${f.name}:month'], fallback: '');
      if (label.isEmpty) continue;
      pts.add(MapEntry(label, ((r['__count'] ?? 0) as num).toInt()));
    }
    return pts.length > months ? pts.sublist(pts.length - months) : pts;
  }

  // ---- auto-discovery helpers --------------------------------------------

  static const Set<String> _techFields = {
    'create_uid',
    'write_uid',
    'company_id',
    'currency_id',
    'message_main_attachment_id',
    'user_id',
    'active',
    '__last_update',
  };

  bool _groupable(FieldInfo f) =>
      f.sortable &&
      !_techFields.contains(f.name) &&
      !f.name.startsWith('message_') &&
      !f.name.startsWith('activity_') &&
      !f.name.startsWith('website_') &&
      const {'boolean', 'selection', 'many2one', 'date', 'datetime'}.contains(f.type);

  // ---- assembly -----------------------------------------------------------

  Future<DashData> build(DashSpec spec) async {
    String? resolved = spec.model;
    if (resolved != null && !resolved.contains('.')) {
      resolved = await resolveModel(resolved) ?? resolved;
    }
    resolved ??= await _firstResolved(spec.modelHints);
    if (resolved == null) {
      throw Exception('Could not find the "${spec.modelHints.join('" / "')}" model on '
          'the server. Tell me its technical name and I will connect it.');
    }
    final String model = resolved;
    final mainMeta = await meta(model);
    final notes = <String>[];

    // ---- base population -------------------------------------------------
    List<dynamic> base = [];
    if (spec.baseCond != null) {
      try {
        base = await spec.baseCond!.toDomain(this, model);
      } catch (e) {
        notes.add('Base filter not applied: ${_clean(e)}');
      }
    }
    base = await _scope(model, base);
    final total = await count(model, base);

    final kpis = <DashKpi>[];
    final trackers = <DashTracker>[];
    final categories = <DashCategory>[];
    final trends = <DashTrend>[];
    final stacks = <DashStack>[];
    var colorIdx = 0;

    // ---- configured tiles (exact Odoo definitions) -------------------------
    final tileValues = <String, num>{};
    final tileDomains = <String, List<dynamic>>{};
    final tileModels = <String, String>{};

    final tileResults = await Future.wait(spec.tiles.map((t) async {
      if (t.kind == TileKind.combine) return null;
      try {
        final tm = t.model == null ? model! : (await resolveModel(t.model!) ?? t.model!);
        final domain =
            await _scope(tm, t.cond == null ? <dynamic>[] : await t.cond!.toDomain(this, tm));
        num value;
        if (t.kind == TileKind.sum) {
          final tmeta = await meta(tm);
          final mf = findField(tmeta, t.measure!);
          if (mf == null) throw StateError('Measure "${t.measure}" not found on $tm');
          value = await sum(tm, mf, domain);
        } else {
          value = await count(tm, domain);
        }
        return _TileResult(t, tm, domain, value, null);
      } catch (e) {
        return _TileResult(t, model!, const [], 0, _clean(e));
      }
    }));

    for (final r in tileResults) {
      if (r == null) continue;
      if (r.error != null) {
        notes.add('Tile "${r.spec.label}" could not be calculated: ${r.error}');
        continue;
      }
      tileValues[r.spec.label] = r.value;
      tileDomains[r.spec.label] = r.domain;
      tileModels[r.spec.label] = r.model;
    }
    // Combined tiles (sums of other tiles) keep the spec's order.
    for (final t in spec.tiles) {
      if (t.kind != TileKind.combine) continue;
      final parts = t.parts.where(tileValues.containsKey).toList();
      if (parts.isEmpty) continue;
      tileValues[t.label] = parts.fold<num>(0, (s, p) => s + tileValues[p]!);
    }
    for (final t in spec.tiles) {
      if (!tileValues.containsKey(t.label)) continue;
      kpis.add(DashKpi(
        t.label,
        tileValues[t.label]!,
        tileModels[t.label] ?? model,
        tileDomains[t.label] ?? const [],
        t.icon,
        t.color,
        drillable: t.kind != TileKind.combine,
      ));
    }

    // ---- configured charts ------------------------------------------------
    final chartResults = await Future.wait(spec.charts.map((c) async {
      try {
        final cm = c.model == null ? model! : (await resolveModel(c.model!) ?? c.model!);
        final cmeta = await meta(cm);
        final domain =
            await _scope(cm, c.cond == null ? <dynamic>[] : await c.cond!.toDomain(this, cm));

        FieldInfo? g = findField(cmeta, c.groupBy, preferNonBoolean: true);
        if (g == null || (g.type == 'boolean' && c.groupByFallbacks.isNotEmpty)) {
          for (final fb in c.groupByFallbacks) {
            final alt = findField(cmeta, fb, preferNonBoolean: true);
            if (alt != null) {
              g = alt;
              break;
            }
          }
        }
        if (g == null) throw StateError('Field "${c.groupBy}" not found on $cm');

        FieldInfo? measure;
        if (c.measure != null) {
          measure = findField(cmeta, c.measure!);
          if (measure == null) throw StateError('Measure "${c.measure}" not found on $cm');
        }
        final buckets = await groups(cm, g, domain, sumOf: measure);
        return DashCategory(c.title, cm, buckets);
      } catch (e) {
        notes.add('Chart "${c.title}" could not be built: ${_clean(e)}');
        return null;
      }
    }));
    for (final c in chartResults) {
      if (c != null && c.buckets.isNotEmpty) categories.add(c);
    }

    // ---- trackers from tiles -----------------------------------------------
    for (final t in spec.trackers) {
      final done = tileValues[t.doneTile];
      final tot = tileValues[t.totalTile];
      if (done == null || tot == null) continue;
      final doneDomain = tileDomains[t.doneTile] ?? const [];
      final totalDomain = tileDomains[t.totalTile] ?? base;
      trackers.add(DashTracker(
        t.label,
        done.round(),
        tot.round(),
        tileModels[t.doneTile] ?? model,
        doneDomain,
        // "Pending" = the total population minus the done set.
        _notIn(totalDomain, doneDomain),
        t.color,
      ));
    }

    // ---- auto analytics ------------------------------------------------------
    final picked = <FieldInfo>[];
    void addPicked(FieldInfo f) {
      if (picked.every((p) => p.name != f.name)) picked.add(f);
    }

    if (spec.patterns.isNotEmpty) {
      final regs = spec.patterns.map((p) => RegExp(p, caseSensitive: false)).toList();
      for (final f in mainMeta.values) {
        if (!_groupable(f)) continue;
        if (regs.any((r) => r.hasMatch(f.name) || r.hasMatch(f.label))) addPicked(f);
      }
    }
    if (spec.standardStudentCharts) {
      for (final name in [
        'hostel_admission_type',
        'gender',
        'hostel_name',
        'state',
        'year',
        'current_term',
        'seat_type',
        'standard_id',
        'fees_structure',
      ]) {
        final f = mainMeta[name];
        if (f != null && _groupable(f)) addPicked(f);
      }
    }
    if (spec.autoPick) {
      const priority = ['member', 'nominee', 'status', 'type', 'categor', 'active', 'state'];
      final candidates = mainMeta.values.where(_groupable).where((f) => !f.isDate).toList();
      candidates.sort((a, b) {
        int rank(FieldInfo f) {
          final s = '${f.name} ${f.label}'.toLowerCase();
          for (var i = 0; i < priority.length; i++) {
            if (s.contains(priority[i])) return i;
          }
          return priority.length;
        }

        return rank(a).compareTo(rank(b));
      });
      for (final f in candidates.take(12)) {
        addPicked(f);
      }
    }

    final fields = picked.take(14).toList();
    final results = await Future.wait(fields.map((f) async {
      try {
        if (f.type == 'boolean' || f.isDate) {
          final doneDomain = f.type == 'boolean'
              ? [...base, [f.name, '=', true]]
              : [...base, [f.name, '!=', false]];
          final restDomain = [...base, [f.name, '=', false]];
          final done = await count(model!, doneDomain);
          return _FieldResult.tracker(
              f, DashTracker(f.label, done, total, model, doneDomain, restDomain, Colors.green));
        }
        final buckets = await groups(model!, f, base);
        return _FieldResult.groups(f, buckets);
      } catch (e) {
        print('Dashboard field ${f.name} skipped: $e');
        return _FieldResult.skipped(f);
      }
    }));

    final haveTiles = spec.tiles.isNotEmpty;
    for (final r in results) {
      if (r.tracker != null) {
        final t = r.tracker!;
        final color = managementColor(colorIdx++);
        trackers.add(DashTracker(
            t.label, t.done, t.total, t.model, t.doneDomain, t.restDomain, color));
        if (!haveTiles) {
          kpis.add(DashKpi(t.label, t.done, model, t.doneDomain, _icon(colorIdx), color));
        }
        if (r.field.isDate) {
          try {
            final pts = await trend(model, r.field, base);
            if (pts.length > 1) trends.add(DashTrend('${r.field.label} by month', pts));
          } catch (_) {}
        }
      } else if (r.buckets != null && r.buckets!.length > 1) {
        categories.add(DashCategory(r.field.label, model, r.buckets!));
        if (!haveTiles) {
          for (final b in r.buckets!.take(6)) {
            if (kpis.length >= 24) break;
            final color = managementColor(colorIdx++);
            kpis.add(DashKpi(b.label, b.count, model, b.domain, _icon(colorIdx), color));
          }
        }
      }
    }

    // ---- matrix: admission type x status ------------------------------------
    final state = mainMeta['state'];
    final admType = mainMeta['hostel_admission_type'];
    if (spec.matrix && admType != null && state != null) {
      try {
        final rows = await client.callKw({
          'model': model,
          'method': 'read_group',
          'args': [],
          'kwargs': {
            'domain': await _scope(model, []),
            'fields': ['hostel_admission_type'],
            'groupby': ['hostel_admission_type', 'state'],
            'lazy': false,
          },
        });
        final cats = <String>[];
        final series = <String>[];
        final cell = <String, int>{};
        for (final r in rows as List) {
          final c = admType.labelFor(r['hostel_admission_type']);
          final s = state.labelFor(r['state']);
          if (!cats.contains(c)) cats.add(c);
          if (!series.contains(s)) series.add(s);
          cell['$c|$s'] = ((r['__count'] ?? 0) as num).toInt();
        }
        series.sort((a, b) {
          int w(String s) => s.toLowerCase().contains('done') ? 0 : 1;
          return w(a).compareTo(w(b));
        });
        if (cats.isNotEmpty && series.isNotEmpty) {
          stacks.add(DashStack('Admission type by status', cats, series, [
            for (final s in series) [for (final c in cats) cell['$c|$s'] ?? 0],
          ]));
        }
      } catch (e) {
        print('Matrix skipped: $e');
      }
    }

    // ---- trend over time ------------------------------------------------------
    if (trends.isEmpty) {
      for (final name in ['application_date', 'create_date']) {
        final f = mainMeta[name];
        if (f == null || !f.isDate) continue;
        try {
          final pts = await trend(model, f, base);
          if (pts.length > 1) {
            trends.add(DashTrend(
                name == 'create_date' ? 'Records created by month' : '${f.label} by month', pts));
            break;
          }
        } catch (_) {}
      }
    }

    if (!haveTiles && fields.isEmpty && !spec.matrix) {
      notes.add('No matching fields were found on "$model" for this report. '
          'Tell me the field names and I will add them.');
    }

    if (_unscopedModels.isNotEmpty) {
      notes.add('The branch filter does not apply to: ${_unscopedModels.join(', ')} '
          '(no stored branch field), so those numbers cover all branches.');
    }

    // ---- hero ------------------------------------------------------------------
    num heroValue = total;
    double? ratio;
    String? ratioLabel;
    if (spec.headlineTile != null && tileValues.containsKey(spec.headlineTile)) {
      heroValue = tileValues[spec.headlineTile]!;
    }
    if (spec.ringTile != null && tileValues.containsKey(spec.ringTile)) {
      final denomKey = spec.ringOfTile ?? spec.headlineTile;
      final denom = denomKey != null && tileValues.containsKey(denomKey)
          ? tileValues[denomKey]!
          : total;
      final num0 = tileValues[spec.ringTile]!;
      if (denom != 0) {
        ratio = (num0 / denom).clamp(0.0, 1.0).toDouble();
        ratioLabel = spec.ringLabel;
      }
    }

    return DashData(
      model: model,
      baseDomain: base,
      heroValue: heroValue,
      heroRatio: ratio,
      heroRatioLabel: ratioLabel,
      total: total == 0 ? heroValue.round() : total,
      kpis: kpis,
      trackers: trackers,
      categories: categories,
      trends: trends,
      stacks: stacks,
      notes: notes,
    );
  }

  Future<String?> _firstResolved(List<String> hints) async {
    for (final h in hints) {
      final m = await resolveModel(h);
      if (m != null) return m;
    }
    return null;
  }

  String _clean(Object e) {
    final s = e.toString().replaceFirst('Bad state: ', '');
    return s.length > 160 ? '${s.substring(0, 160)}…' : s;
  }

  /// Domain for "records in [total] but not in [done]".
  List<dynamic> _notIn(List<dynamic> total, List<dynamic> done) {
    if (done.isEmpty) return const [];
    // (total) AND NOT (done)
    return [
      if (total.isNotEmpty) ...[
        '&',
        ...total,
      ],
      '!',
      ...done,
    ];
  }
}

class _TileResult {
  final TileSpec spec;
  final String model;
  final List<dynamic> domain;
  final num value;
  final String? error;

  const _TileResult(this.spec, this.model, this.domain, this.value, this.error);
}

class _FieldResult {
  final FieldInfo field;
  final DashTracker? tracker;
  final List<GroupBucket>? buckets;

  const _FieldResult._(this.field, this.tracker, this.buckets);

  factory _FieldResult.tracker(FieldInfo f, DashTracker t) => _FieldResult._(f, t, null);
  factory _FieldResult.groups(FieldInfo f, List<GroupBucket> b) => _FieldResult._(f, null, b);
  factory _FieldResult.skipped(FieldInfo f) => _FieldResult._(f, null, null);
}
