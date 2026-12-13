/// Display helpers for raw Odoo JSON-RPC values.
///
/// Odoo returns an empty field as `false` (not null), a many2one as
/// `[id, "Display Name"]`, and a many2many/one2many as a list of ids. Using
/// string interpolation directly on those produces "false", "[12, Name]"
/// and "[1, 2, 3]" in the UI — these helpers turn them into clean text.
library;

/// Clean display text for any Odoo value. Empty (`null` / `false` / blank)
/// becomes [fallback]; a many2one `[id, name]` becomes just the name.
String odooText(dynamic v, {String fallback = ''}) {
  if (v == null || v == false) return fallback;
  if (v is List) {
    if (v.length == 2 && v[0] is int) {
      final name = v[1];
      if (name == null || name == false) return fallback;
      final s = name.toString().trim();
      return s.isEmpty ? fallback : s;
    }
    // Plain list (e.g. many2many ids) — nothing human-readable to show.
    return v.isEmpty ? fallback : v.join(', ');
  }
  final s = v.toString().trim();
  return s.isEmpty ? fallback : s;
}

/// The human message of an Odoo error (a UserError / ValidationError text),
/// without the "OdooException:" prefix or any traceback that follows it.
String odooError(dynamic error, {int maxLength = 320}) {
  var text = error.toString();
  text = text.replaceFirst(RegExp(r'^\w*Exception:\s*'), '');
  final trace = text.indexOf('Traceback');
  if (trace > 0) text = text.substring(0, trace);
  text = text.trim();
  return text.length > maxLength ? '${text.substring(0, maxLength)}…' : text;
}

/// True when [v] carries a real value (not null / false / blank).
bool odooHas(dynamic v) => odooText(v).isNotEmpty;

/// Many2one as "Name (id)" — used where both the name and its id matter,
/// e.g. a student.
String odooNameWithId(dynamic v, {String fallback = ''}) {
  if (v is List && v.length == 2 && v[0] is int) {
    final name = odooText(v);
    return name.isEmpty ? '${v[0]}' : '$name (${v[0]})';
  }
  return odooText(v, fallback: fallback);
}

/// The numeric id inside a many2one, or null.
int? odooId(dynamic v) {
  if (v is List && v.isNotEmpty && v[0] is int) return v[0] as int;
  if (v is int) return v;
  return null;
}

/// Turns a selection key like `not_paid` into "Not Paid" for display.
String odooLabel(dynamic v, {String fallback = ''}) {
  final s = odooText(v, fallback: fallback);
  if (s.isEmpty || s == fallback) return s;
  if (!s.contains('_') && s != s.toLowerCase()) return s; // already pretty
  return s
      .split(RegExp(r'[_\s]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join(' ');
}
