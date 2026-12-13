import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/services/branch_filter.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Management → WhatsApp Bulk Send.
///
/// Sends an approved Meta WhatsApp *template* message with a PDF attached
/// to many students at once. The app never talks to Meta and never holds
/// the access token — it only calls `rvg.whatsapp.log.send_bulk` on the
/// Odoo server (module `rvg_whatsapp`), which uploads the PDF, sends the
/// messages and logs every recipient.
class WhatsappBulkSendScreen extends StatefulWidget {
  final OdooClient client;

  const WhatsappBulkSendScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<WhatsappBulkSendScreen> createState() => _WhatsappBulkSendScreenState();
}

class _WhatsappBulkSendScreenState extends State<WhatsappBulkSendScreen> {
  static const int _maxPdfBytes = 15 * 1024 * 1024;

  late Future<Map<String, dynamic>> _setupFuture;
  late Future<List<Map<String, dynamic>>> _studentsFuture;

  String _mode = 'invoice'; // invoice | pdf
  String _target = 'student'; // student | father | both
  PlatformFile? _pdf;

  final TextEditingController _template = TextEditingController();
  final TextEditingController _language = TextEditingController();
  final List<TextEditingController> _params = [TextEditingController(text: '{name}')];
  bool _setupApplied = false;

  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _gender = 'all';
  String _hostel = 'all';
  List<BranchOption> _branches = [];
  int? _branchId;
  final Set<int> _selected = {};

  bool _sending = false;
  int _done = 0;
  int _total = 0;
  final List<Map<String, dynamic>> _results = [];

  @override
  void initState() {
    super.initState();
    _setupFuture = _loadSetup();
    _studentsFuture = _loadStudents();
    BranchFilter.load(widget.client).then((list) {
      if (mounted) setState(() => _branches = list);
    });
    _search.addListener(() => setState(() => _query = _search.text.trim().toLowerCase()));
  }

  @override
  void dispose() {
    _template.dispose();
    _language.dispose();
    for (final c in _params) {
      c.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // DATA
  // ---------------------------------------------------------------------

  Future<Map<String, dynamic>> _loadSetup() async {
    final r = await widget.client.callKw({
      'model': 'rvg.whatsapp.log',
      'method': 'get_setup',
      'args': [],
      'kwargs': {},
    });
    return Map<String, dynamic>.from(r as Map);
  }

  /// Current hostel residents (a room is allotted), optionally narrowed to
  /// one branch.
  Future<List<Map<String, dynamic>>> _loadStudents() async {
    String? branchField;
    if (_branchId != null) {
      final bm = await BranchFilter.branchModel(widget.client);
      if (bm != null) branchField = await BranchFilter.fieldOn(widget.client, 'student.student', bm);
    }
    final r = await widget.client.callKw({
      'model': 'student.student',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['room_no', '!=', false],
          if (branchField != null) [branchField, '=', _branchId],
        ],
        'fields': [
          'student_name',
          'student_code',
          'student_mobile_no',
          'father_mobile_no',
          'hostel_name',
          'gender',
        ],
        'order': 'student_name',
        'limit': 3000,
      },
    });
    return List<Map<String, dynamic>>.from(
        (r as List).map((e) => Map<String, dynamic>.from(e as Map)));
  }

  // ---------------------------------------------------------------------
  // HELPERS
  // ---------------------------------------------------------------------

  String _genderKey(dynamic v) {
    final g = odooText(v).toLowerCase();
    if (g.isEmpty) return 'other';
    if (g.startsWith('f')) return 'female';
    if (g.startsWith('m')) return 'male';
    return 'other';
  }

  String _numbersLabel(Map<String, dynamic> s) {
    final student = odooText(s['student_mobile_no']);
    final father = odooText(s['father_mobile_no']);
    switch (_target) {
      case 'father':
        return father;
      case 'both':
        return [student, father].where((e) => e.isNotEmpty).join(' · ');
      default:
        return student;
    }
  }

  List<Map<String, dynamic>> _filtered(List<Map<String, dynamic>> all) {
    return all.where((s) {
      if (_gender != 'all' && _genderKey(s['gender']) != _gender) return false;
      if (_hostel != 'all' && odooText(s['hostel_name']) != _hostel) return false;
      if (_query.isEmpty) return true;
      return odooText(s['student_name']).toLowerCase().contains(_query) ||
          odooText(s['student_code']).toLowerCase().contains(_query) ||
          odooText(s['student_mobile_no']).toLowerCase().contains(_query);
    }).toList();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.single;
    if (file.bytes == null) {
      _snack('Could not read that file.');
      return;
    }
    if (file.size > _maxPdfBytes) {
      _snack('That PDF is larger than 15 MB.');
      return;
    }
    setState(() => _pdf = file);
  }

  // ---------------------------------------------------------------------
  // SENDING
  // ---------------------------------------------------------------------

  Future<void> _send(List<Map<String, dynamic>> all) async {
    if (_sending) return;
    if (_selected.isEmpty) {
      _snack('Select at least one student.');
      return;
    }
    if (_template.text.trim().isEmpty) {
      _snack('Enter the approved template name.');
      return;
    }
    if (_mode == 'pdf' && _pdf == null) {
      _snack('Choose the PDF to send.');
      return;
    }

    final selectedStudents = all.where((s) => _selected.contains(s['id'])).toList();
    final withNumber = selectedStudents.where((s) => _numbersLabel(s).isNotEmpty).length;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Send on WhatsApp?', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          '${selectedStudents.length} students selected '
          '($withNumber with a mobile number).\n\n'
          'Template: ${_template.text.trim()}\n'
          'PDF: ${_mode == 'pdf' ? _pdf!.name : "each student's unpaid invoice"}\n\n'
          'Meta charges for every message delivered. This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send')),
        ],
      ),
    );
    if (ok != true) return;

    final ids = selectedStudents.map((s) => s['id'] as int).toList();
    final chunkSize = _mode == 'invoice' ? 10 : 25;
    final bodyParams = _params.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();
    final batch = DateTime.now().millisecondsSinceEpoch.toString();

    setState(() {
      _sending = true;
      _done = 0;
      _total = ids.length;
      _results.clear();
    });

    try {
      int? attachmentId;
      if (_mode == 'pdf') {
        attachmentId = await widget.client.callKw({
          'model': 'ir.attachment',
          'method': 'create',
          'args': [
            {
              'name': _pdf!.name,
              'datas': base64Encode(_pdf!.bytes!),
              'mimetype': 'application/pdf',
              'type': 'binary',
            }
          ],
          'kwargs': {},
        }) as int;
      }

      String? mediaId;
      for (var i = 0; i < ids.length; i += chunkSize) {
        final chunk = ids.sublist(i, (i + chunkSize).clamp(0, ids.length));
        try {
          final res = await widget.client.callKw({
            'model': 'rvg.whatsapp.log',
            'method': 'send_bulk',
            'args': [],
            'kwargs': {
              'student_ids': chunk,
              'mode': _mode,
              'target': _target,
              'body_params': bodyParams,
              'attachment_id': attachmentId,
              'media_id': mediaId,
              'template_name': _template.text.trim(),
              'template_language': _language.text.trim(),
              'batch': batch,
            },
          });
          mediaId = (res['media_id'] ?? mediaId)?.toString();
          for (final r in (res['results'] as List)) {
            _results.add(Map<String, dynamic>.from(r as Map));
          }
        } catch (e) {
          // Whole chunk failed (e.g. Meta rejected the upload, bad
          // settings) — record why and stop on the first chunk, since
          // every later chunk would fail the same way.
          for (final id in chunk) {
            final s = all.firstWhere((x) => x['id'] == id, orElse: () => {});
            _results.add({
              'student_id': id,
              'name': odooText(s['student_name']),
              'mobile': '',
              'status': 'failed',
              'error': friendlyError(e),
            });
          }
          if (i == 0) {
            if (mounted) setState(() => _done = ids.length);
            break;
          }
        }
        if (mounted) setState(() => _done = (i + chunk.length).clamp(0, ids.length));
      }
    } catch (e) {
      _snack('Could not start sending: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // ---------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('WhatsApp Bulk Send')),
      body: AppScreenBackground(
        child: FutureBuilder<Map<String, dynamic>>(
          future: _setupFuture,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            }
            if (snap.hasError) {
              return ErrorView(
                message: 'The WhatsApp module is not available on the server. Install '
                    '"RVG WhatsApp Bulk Sender" in Odoo first.\n\n${friendlyError(snap.error)}',
              );
            }
            final setup = snap.data!;
            if (setup['can_send'] != true) {
              return const EmptyState(
                message: 'You do not have WhatsApp sending access.\n'
                    'Ask an admin to add you to "WhatsApp: Bulk Sender".',
                icon: Icons.lock_outline,
              );
            }
            if (setup['configured'] != true) {
              return const EmptyState(
                message: 'WhatsApp is not configured yet.\n'
                    'An admin must fill in WhatsApp > Settings in Odoo.',
                icon: Icons.settings_outlined,
              );
            }
            if (!_setupApplied) {
              _setupApplied = true;
              _template.text = odooText(setup['template_name']);
              _language.text = odooText(setup['template_language'], fallback: 'en');
            }
            return _buildForm();
          },
        ),
      ),
    );
  }

  Widget _buildForm() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _studentsFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading students...');
        }
        if (snap.hasError) {
          return ErrorView(message: 'Error: ${friendlyError(snap.error)}');
        }
        final all = snap.data!;
        final filtered = _filtered(all);
        final hostels = all
            .map((s) => odooText(s['hostel_name']))
            .where((h) => h.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
        final allFilteredSelected =
            filtered.isNotEmpty && filtered.every((s) => _selected.contains(s['id']));

        return Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: _buildSettingsCard()),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      child: _buildAudienceFilters(hostels),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
                      child: Row(
                        children: [
                          Checkbox(
                            value: allFilteredSelected,
                            onChanged: filtered.isEmpty
                                ? null
                                : (v) => setState(() {
                                      for (final s in filtered) {
                                        if (v == true) {
                                          _selected.add(s['id'] as int);
                                        } else {
                                          _selected.remove(s['id']);
                                        }
                                      }
                                    }),
                          ),
                          Expanded(
                            child: Text(
                              'Select all shown (${filtered.length}) · ${_selected.length} selected',
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary),
                            ),
                          ),
                          if (_selected.isNotEmpty)
                            TextButton(
                                onPressed: () => setState(_selected.clear),
                                child: const Text('Clear')),
                        ],
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, i) {
                      final s = filtered[i];
                      final id = s['id'] as int;
                      final numbers = _numbersLabel(s);
                      return CheckboxListTile(
                        dense: true,
                        value: _selected.contains(id),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _selected.add(id);
                          } else {
                            _selected.remove(id);
                          }
                        }),
                        title: Text(odooText(s['student_name'], fallback: 'Student #$id'),
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                        subtitle: Text(
                          [
                            odooText(s['student_code']),
                            numbers.isEmpty ? 'no number' : numbers,
                          ].where((e) => e.isNotEmpty).join(' · '),
                          style: TextStyle(
                              fontSize: 12,
                              color: numbers.isEmpty ? AppColors.danger : AppColors.textSecondary),
                        ),
                      );
                    },
                  ),
                  if (_results.isNotEmpty || _sending)
                    SliverToBoxAdapter(child: _buildResults()),
                  const SliverToBoxAdapter(child: SizedBox(height: 90)),
                ],
              ),
            ),
            _buildSendBar(all),
          ],
        );
      },
    );
  }

  Widget _buildSettingsCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('What to send',
              style: TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                AppFilterChip(
                  label: "Each student's invoice",
                  selected: _mode == 'invoice',
                  onTap: () => setState(() => _mode = 'invoice'),
                ),
                AppFilterChip(
                  label: 'One PDF to all',
                  selected: _mode == 'pdf',
                  onTap: () => setState(() => _mode = 'pdf'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (_mode == 'invoice')
            const Text(
              "Each student gets their own latest unpaid invoice as a PDF. Students with "
              "no unpaid invoice are skipped.",
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            )
          else
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _sending ? null : _pickPdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: Text(_pdf == null ? 'Choose PDF' : 'Change PDF'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _pdf == null
                        ? 'No file chosen'
                        : '${_pdf!.name} (${(_pdf!.size / 1024).round()} KB)',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          const Divider(height: 24),
          const Text('Message template',
              style: TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _template,
                  decoration: const InputDecoration(
                      labelText: 'Approved template name', isDense: true),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 1,
                child: TextField(
                  controller: _language,
                  decoration: const InputDecoration(labelText: 'Language', isDense: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Template variables ({{1}}, {{2}} …). You can use {name} {code} {invoice} {amount} {due}.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          for (var i = 0; i < _params.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _params[i],
                      decoration: InputDecoration(labelText: 'Variable {{${i + 1}}}', isDense: true),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline, color: AppColors.danger),
                    onPressed: () => setState(() => _params.removeAt(i).dispose()),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _params.add(TextEditingController())),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add variable'),
            ),
          ),
          const Divider(height: 24),
          const Text('Send to',
              style: TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in const [
                  ['student', "Student's number"],
                  ['father', "Father's number"],
                  ['both', 'Both'],
                ])
                  AppFilterChip(
                    label: t[1],
                    selected: _target == t[0],
                    onTap: () => setState(() => _target = t[0]),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAudienceFilters(List<String> hostels) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_branches.length > 1) ...[
          BranchChips(
            branches: _branches,
            selectedId: _branchId,
            onChanged: (id) => setState(() {
              _branchId = id;
              _selected.clear(); // a selection must never carry over between branches
              _studentsFuture = _loadStudents();
            }),
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: _search,
          decoration: InputDecoration(
            hintText: 'Search name, code or mobile',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _query.isNotEmpty
                ? IconButton(icon: const Icon(Icons.close, size: 18), onPressed: _search.clear)
                : null,
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final g in const [
                ['all', 'All'],
                ['male', 'Boys'],
                ['female', 'Girls'],
              ])
                AppFilterChip(
                  label: g[1],
                  selected: _gender == g[0],
                  onTap: () => setState(() => _gender = g[0]),
                ),
              if (hostels.length > 1) ...[
                const SizedBox(width: 8),
                AppFilterChip(
                  label: 'All hostels',
                  selected: _hostel == 'all',
                  color: AppColors.primaryDark,
                  onTap: () => setState(() => _hostel = 'all'),
                ),
                for (final h in hostels)
                  AppFilterChip(
                    label: h,
                    selected: _hostel == h,
                    color: AppColors.primaryDark,
                    onTap: () => setState(() => _hostel = h),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResults() {
    final sent = _results.where((r) => r['status'] == 'sent').length;
    final failed = _results.where((r) => r['status'] == 'failed').toList();
    final skipped = _results.where((r) => r['status'] == 'skipped').toList();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_sending ? 'Sending… $_done / $_total' : 'Result',
              style: const TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          if (_sending) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
          ],
          const SizedBox(height: 8),
          Wrap(
            children: [
              AppTag(label: '$sent sent', icon: Icons.check_circle_outline, color: AppColors.success),
              AppTag(
                  label: '${failed.length} failed',
                  icon: Icons.error_outline,
                  color: AppColors.danger),
              AppTag(
                  label: '${skipped.length} skipped',
                  icon: Icons.remove_circle_outline,
                  color: AppColors.textSecondary),
            ],
          ),
          for (final r in [...failed, ...skipped])
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${odooText(r['name'], fallback: 'Student')}'
                '${odooText(r['mobile']).isEmpty ? '' : ' (${odooText(r['mobile'])})'}'
                ' — ${odooText(r['error'], fallback: odooText(r['status']))}',
                style: TextStyle(
                  fontSize: 12,
                  color: r['status'] == 'failed' ? AppColors.danger : AppColors.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSendBar(List<Map<String, dynamic>> all) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, -2)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            onPressed: _sending || _selected.isEmpty ? null : () => _send(all),
            icon: _sending
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send_outlined, size: 18),
            label: Text(_sending
                ? 'Sending $_done / $_total'
                : 'Send to ${_selected.length} student${_selected.length == 1 ? '' : 's'}'),
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.white),
          ),
        ),
      ),
    );
  }
}
