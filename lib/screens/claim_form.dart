import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/claim_reimbursement.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// A file attached to the claim form: either already on the server
/// (`id` set) or newly picked (`bytes` set).
class _FileItem {
  final int? id;
  final String name;
  final Uint8List? bytes;

  const _FileItem({this.id, required this.name, this.bytes});
}

/// Student form to file a claim — or, with [claimId], to fix and resubmit a
/// claim that is still a draft. Pops `true` when anything was saved.
class ClaimFormScreen extends StatefulWidget {
  final OdooClient client;
  final int? claimId;

  const ClaimFormScreen({Key? key, required this.client, this.claimId}) : super(key: key);

  @override
  State<ClaimFormScreen> createState() => _ClaimFormScreenState();
}

class _ClaimFormScreenState extends State<ClaimFormScreen> {
  static const int _maxFileBytes = 10 * 1024 * 1024;
  static final RegExp _ifscRe = RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$');
  static final RegExp _accountRe = RegExp(r'^\d{9,18}$');

  static const List<List<String>> _travelModes = [
    ['auto', 'Auto Rickshaw'],
    ['bus', 'Bus'],
    ['train', 'Train'],
    ['taxi', 'Taxi / Cab'],
    ['other', 'Other'],
  ];

  final _formKey = GlobalKey<FormState>();

  final _uid = TextEditingController();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  String _hostel = '';
  final _eventName = TextEditingController();
  DateTime? _eventDate;
  final _review = TextEditingController();
  String _travelMode = 'auto';
  final _from = TextEditingController();
  final _to = TextEditingController();
  final _amount = TextEditingController();
  final _holder = TextEditingController();
  final _account = TextEditingController();
  final _bank = TextEditingController();
  final _branch = TextEditingController();
  final _ifsc = TextEditingController();

  final List<_FileItem> _proofs = [];
  final List<_FileItem> _cheques = [];

  bool _loading = true;
  bool _saving = false;
  bool _studentFound = false; // UID/name/mobile came from the student record

  bool get _editing => widget.claimId != null;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    for (final c in [
      _uid, _name, _mobile, _eventName, _review, _from, _to, _amount,
      _holder, _account, _bank, _branch, _ifsc,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    try {
      if (_editing) {
        await _loadExisting();
      } else {
        await _prefillStudent();
      }
    } catch (e) {
      print('Claim form init failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// UID, name and mobile come from the logged-in student's own record so a
  /// claim can't be filed under someone else's UID.
  Future<void> _prefillStudent() async {
    final studentId = await SessionHelper.getStudentId();
    if (studentId == null) return;
    final rows = await widget.client.callKw({
      'model': 'hostel.student',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['student_id', '=', studentId]
        ],
        'fields': ['display_name', 'student_code', 'student_mobile_no', 'hostel_info_id'],
        'limit': 1,
      },
    });
    if ((rows as List).isEmpty) return;
    final s = rows.first;
    _uid.text = odooText(s['student_code']);
    _name.text = odooText(s['display_name']);
    _mobile.text = odooText(s['student_mobile_no']);
    _holder.text = _name.text;
    _hostel = odooText(s['hostel_info_id']);
    _studentFound = _uid.text.isNotEmpty;
  }

  Future<void> _loadExisting() async {
    final rows = await widget.client.callKw({
      'model': kClaimModel,
      'method': 'read',
      'args': [
        [widget.claimId]
      ],
      'kwargs': {
        'fields': [
          'student_uid', 'student_name', 'mobile', 'hostel_name', 'event_name', 'event_date',
          'description', 'travel_mode', 'travel_from', 'travel_to', 'claim_amount',
          'bank_account_holder', 'bank_account_number', 'bank_name', 'bank_branch', 'bank_ifsc',
          'proof_attachment_ids', 'cheque_attachment_ids',
        ],
      },
    });
    final r = (rows as List).first;
    _uid.text = odooText(r['student_uid']);
    _name.text = odooText(r['student_name']);
    _mobile.text = odooText(r['mobile']);
    _hostel = odooText(r['hostel_name']);
    _studentFound = true;
    _eventName.text = odooText(r['event_name']);
    _eventDate = DateTime.tryParse(odooText(r['event_date']));
    _review.text = odooText(r['description']);
    _travelMode = odooText(r['travel_mode'], fallback: 'auto');
    _from.text = odooText(r['travel_from']);
    _to.text = odooText(r['travel_to']);
    _amount.text = ((r['claim_amount'] as num?) ?? 0).toString();
    _holder.text = odooText(r['bank_account_holder']);
    _account.text = odooText(r['bank_account_number']);
    _bank.text = odooText(r['bank_name']);
    _branch.text = odooText(r['bank_branch']);
    _ifsc.text = odooText(r['bank_ifsc']);

    Future<List<_FileItem>> existing(dynamic ids) async {
      final list = (ids is List) ? ids.whereType<int>().toList() : <int>[];
      if (list.isEmpty) return [];
      final atts = await widget.client.callKw({
        'model': 'ir.attachment',
        'method': 'read',
        'args': [list],
        'kwargs': {
          'fields': ['name']
        },
      });
      return [
        for (final a in atts as List) _FileItem(id: a['id'] as int, name: odooText(a['name']))
      ];
    }

    _proofs.addAll(await existing(r['proof_attachment_ids']));
    _cheques.addAll(await existing(r['cheque_attachment_ids']));
  }

  // ---------------------------------------------------------------------
  // Files
  // ---------------------------------------------------------------------

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickFiles(List<_FileItem> target) async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      withData: true,
    );
    if (result == null) return;
    for (final f in result.files) {
      if (f.bytes == null) continue;
      if (f.size > _maxFileBytes) {
        _snack('"${f.name}" is larger than 10 MB.');
        continue;
      }
      setState(() => target.add(_FileItem(name: f.name, bytes: f.bytes)));
    }
  }

  Future<void> _takePhoto(List<_FileItem> target) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1800,
      maxHeight: 1800,
      imageQuality: 80,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (bytes.length > _maxFileBytes) {
      _snack('That photo is larger than 10 MB.');
      return;
    }
    setState(() => target.add(_FileItem(name: 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg', bytes: bytes)));
  }

  String _mime(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.pdf')) return 'application/pdf';
    return 'image/jpeg';
  }

  /// Uploads any newly picked files against [claimId] and returns every
  /// attachment id (already-saved ones plus the new ones), in order.
  Future<List<int>> _upload(int claimId, List<_FileItem> items) async {
    final ids = <int>[];
    for (final item in items) {
      if (item.id != null) {
        ids.add(item.id!);
        continue;
      }
      final id = await widget.client.callKw({
        'model': 'ir.attachment',
        'method': 'create',
        'args': [
          {
            'name': item.name,
            'datas': base64Encode(item.bytes!),
            'res_model': kClaimModel,
            'res_id': claimId,
            'mimetype': _mime(item.name),
          }
        ],
        'kwargs': {},
      });
      ids.add(id as int);
    }
    return ids;
  }

  // ---------------------------------------------------------------------
  // Submit
  // ---------------------------------------------------------------------

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _eventDate ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: now,
      helpText: 'Event date',
    );
    if (d != null) setState(() => _eventDate = d);
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      _snack('Please fix the highlighted fields.');
      return;
    }
    if (_eventDate == null) {
      _snack('Choose the event date.');
      return;
    }
    if (_proofs.isEmpty) {
      _snack('Add the proof of travel payment.');
      return;
    }
    if (_cheques.isEmpty) {
      _snack('Add the cancelled cheque / passbook photo.');
      return;
    }

    final vals = <String, dynamic>{
      'student_uid': _uid.text.trim(),
      'student_name': _name.text.trim(),
      'mobile': _mobile.text.trim(),
      'hostel_name': _hostel,
      'event_name': _eventName.text.trim(),
      'event_date': DateFormat('yyyy-MM-dd').format(_eventDate!),
      'description': _review.text.trim(),
      'travel_mode': _travelMode,
      'travel_from': _from.text.trim(),
      'travel_to': _to.text.trim(),
      'claim_amount': double.parse(_amount.text.trim()),
      'bank_account_holder': _holder.text.trim(),
      'bank_account_number': _account.text.replaceAll(' ', ''),
      'bank_name': _bank.text.trim(),
      'bank_branch': _branch.text.trim(),
      'bank_ifsc': _ifsc.text.replaceAll(' ', '').toUpperCase(),
    };

    setState(() => _saving = true);
    int? claimId = widget.claimId;
    try {
      if (claimId == null) {
        claimId = await widget.client.callKw({
          'model': kClaimModel,
          'method': 'create',
          'args': [vals],
          'kwargs': {},
        }) as int;
      } else {
        await widget.client.callKw({
          'model': kClaimModel,
          'method': 'write',
          'args': [
            [claimId],
            vals,
          ],
          'kwargs': {},
        });
      }

      final proofIds = await _upload(claimId, _proofs);
      final chequeIds = await _upload(claimId, _cheques);
      await widget.client.callKw({
        'model': kClaimModel,
        'method': 'write',
        'args': [
          [claimId],
          {
            'proof_attachment_ids': [
              [6, 0, proofIds]
            ],
            'cheque_attachment_ids': [
              [6, 0, chequeIds]
            ],
          },
        ],
        'kwargs': {},
      });
    } catch (e) {
      // Nothing was submitted; the claim (if it got created) stays a draft.
      if (mounted) setState(() => _saving = false);
      _showProblem('Could not save the claim', odooError(e), savedDraft: claimId != null);
      return;
    }

    try {
      await widget.client.callKw({
        'model': kClaimModel,
        'method': 'action_submit',
        'args': [
          [claimId]
        ],
        'kwargs': {},
      });
    } catch (e) {
      // e.g. claim window closed, duplicate proof. Saved as a draft the
      // student can reopen, correct and resubmit.
      if (mounted) setState(() => _saving = false);
      await _showProblem('Saved as a draft — not submitted yet', odooError(e), savedDraft: true);
      if (mounted) Navigator.of(context).pop(true);
      return;
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (_) => const CelebrationDialog(
        title: 'Claim Submitted!',
        message: 'The office will review your claim.',
      ),
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _showProblem(String title, String message, {required bool savedDraft}) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          '$message${savedDraft ? '\n\nYour entries are saved as a draft under My Claims. '
              'Open it to correct and submit again, or contact the office.' : ''}',
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------

  String? _required(String? v, String what) =>
      (v == null || v.trim().isEmpty) ? 'Enter $what' : null;

  Widget _section(String title, IconData icon, List<Widget> children) {
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Text(title,
                  style: const TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _gap() => const SizedBox(height: 12);

  Widget _fileBlock(String title, String hint, List<_FileItem> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
        const SizedBox(height: 2),
        Text(hint, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in items)
              InputChip(
                avatar: Icon(
                    f.name.toLowerCase().endsWith('.pdf')
                        ? Icons.picture_as_pdf_outlined
                        : Icons.image_outlined,
                    size: 16),
                label: Text(f.name.length > 22 ? '${f.name.substring(0, 20)}…' : f.name,
                    style: const TextStyle(fontSize: 12)),
                onDeleted: _saving ? null : () => setState(() => items.remove(f)),
              ),
          ],
        ),
        Row(
          children: [
            TextButton.icon(
              onPressed: _saving ? null : () => _takePhoto(items),
              icon: const Icon(Icons.camera_alt_outlined, size: 18),
              label: const Text('Take photo'),
            ),
            TextButton.icon(
              onPressed: _saving ? null : () => _pickFiles(items),
              icon: const Icon(Icons.attach_file, size: 18),
              label: const Text('Choose file'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit Claim' : 'New Claim')),
      body: AppScreenBackground(
        child: _loading
            ? const LoadingView()
            : Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    _section('Student & event', Icons.school_outlined, [
                      TextFormField(
                        controller: _uid,
                        readOnly: _studentFound,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(labelText: 'Student UID'),
                        validator: (v) => _required(v, 'your student UID'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _name,
                        readOnly: _studentFound,
                        decoration: const InputDecoration(labelText: 'Student name'),
                        validator: (v) => _required(v, 'your name'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _mobile,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'Mobile number'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _eventName,
                        decoration: const InputDecoration(labelText: 'Event name'),
                        validator: (v) => _required(v, 'the event name'),
                      ),
                      _gap(),
                      InkWell(
                        onTap: _pickDate,
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Event date',
                            suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                          ),
                          child: Text(_eventDate == null
                              ? 'Select date'
                              : DateFormat('d MMM yyyy').format(_eventDate!)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Claims are accepted from the event date up to a couple of days after it.',
                        style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                      ),
                    ]),
                    _section('Review of the session', Icons.rate_review_outlined, [
                      TextFormField(
                        controller: _review,
                        minLines: 4,
                        maxLines: 8,
                        decoration: const InputDecoration(
                          labelText: 'Key learnings',
                          hintText: 'A few bullet points about what you learned...',
                          alignLabelWithHint: true,
                        ),
                        validator: (v) => _required(v, 'a short review'),
                      ),
                    ]),
                    _section('Travel', Icons.directions_bus_outlined, [
                      DropdownButtonFormField<String>(
                        value: _travelMode,
                        decoration: const InputDecoration(labelText: 'Travel mode'),
                        items: [
                          for (final m in _travelModes)
                            DropdownMenuItem(value: m[0], child: Text(m[1])),
                        ],
                        onChanged: (v) => setState(() => _travelMode = v ?? 'auto'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _from,
                        decoration: const InputDecoration(labelText: 'Travelled from'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _to,
                        decoration: const InputDecoration(labelText: 'Travelled to'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _amount,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'Claim amount (₹)', prefixText: '₹ '),
                        validator: (v) {
                          final n = double.tryParse((v ?? '').trim());
                          if (n == null || n <= 0) return 'Enter an amount above zero';
                          return null;
                        },
                      ),
                      _gap(),
                      _fileBlock('Proof of payment (travel)',
                          'Ticket, receipt or UPI screenshot. JPG, PNG or PDF, up to 10 MB each.',
                          _proofs),
                    ]),
                    _section('Bank details for the refund', Icons.account_balance_outlined, [
                      TextFormField(
                        controller: _holder,
                        decoration: const InputDecoration(labelText: 'Account holder name'),
                        validator: (v) => _required(v, 'the account holder name'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _account,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Account number'),
                        validator: (v) => _accountRe.hasMatch((v ?? '').replaceAll(' ', ''))
                            ? null
                            : 'Digits only, 9 to 18 digits',
                      ),
                      _gap(),
                      TextFormField(
                        controller: _bank,
                        decoration: const InputDecoration(labelText: 'Bank name'),
                        validator: (v) => _required(v, 'the bank name'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _branch,
                        decoration: const InputDecoration(labelText: 'Branch (optional)'),
                      ),
                      _gap(),
                      TextFormField(
                        controller: _ifsc,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(labelText: 'IFSC code', hintText: 'SBIN0001234'),
                        validator: (v) => _ifscRe.hasMatch((v ?? '').replaceAll(' ', '').toUpperCase())
                            ? null
                            : '11 characters, e.g. SBIN0001234',
                      ),
                      _gap(),
                      _fileBlock('Cancelled cheque / passbook photo',
                          'A clear photo of a cancelled cheque or the first page of your passbook.',
                          _cheques),
                    ]),
                    SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: _saving ? null : _submit,
                        icon: _saving
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.send_outlined, size: 18),
                        label: Text(_saving ? 'Submitting...' : 'Submit claim'),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
