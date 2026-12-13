import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:untitled/screens/claim_form.dart';
import 'package:untitled/screens/claim_reimbursement.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// One claim in full. Students see their own; claim staff see anyone's and
/// can add office remarks; claim managers can approve, reject, mark paid or
/// reset to draft. Pops `true` when the claim changed.
class ClaimDetailScreen extends StatefulWidget {
  final OdooClient client;
  final int claimId;
  final bool isStaff;
  final bool isManager;

  const ClaimDetailScreen({
    Key? key,
    required this.client,
    required this.claimId,
    required this.isStaff,
    required this.isManager,
  }) : super(key: key);

  @override
  State<ClaimDetailScreen> createState() => _ClaimDetailScreenState();
}

class _Detail {
  final Map<String, dynamic> claim;
  final List<Map<String, dynamic>> proofs;
  final List<Map<String, dynamic>> cheques;

  const _Detail(this.claim, this.proofs, this.cheques);
}

class _ClaimDetailScreenState extends State<ClaimDetailScreen> {
  late Future<_Detail> _future;
  bool _busy = false;
  bool _changed = false;
  final TextEditingController _remarks = TextEditingController();
  bool _remarksLoaded = false;

  static const Map<String, String> _modes = {
    'auto': 'Auto Rickshaw',
    'bus': 'Bus',
    'train': 'Train',
    'taxi': 'Taxi / Cab',
    'other': 'Other',
  };

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  void _reload() => setState(() {
        _future = _load();
        _remarksLoaded = false;
      });

  Future<_Detail> _load() async {
    final rows = await widget.client.callKw({
      'model': kClaimModel,
      'method': 'read',
      'args': [
        [widget.claimId]
      ],
      'kwargs': {
        'fields': [
          'name', 'state', 'currency_id', 'student_uid', 'student_name', 'mobile',
          'hostel_name', 'event_name', 'event_date', 'description', 'travel_mode',
          'travel_from', 'travel_to', 'claim_amount', 'bank_account_holder',
          'bank_account_number', 'bank_name', 'bank_branch', 'bank_ifsc',
          'proof_attachment_ids', 'cheque_attachment_ids', 'submitted_date', 'approved_by',
          'approved_date', 'reject_reason', 'payment_date', 'payment_reference',
          'office_remarks',
        ],
      },
    });
    final claim = Map<String, dynamic>.from((rows as List).first as Map);

    Future<List<Map<String, dynamic>>> files(dynamic ids) async {
      final list = (ids is List) ? ids.whereType<int>().toList() : <int>[];
      if (list.isEmpty) return [];
      final atts = await widget.client.callKw({
        'model': 'ir.attachment',
        'method': 'read',
        'args': [list],
        'kwargs': {
          'fields': ['name', 'mimetype']
        },
      });
      return List<Map<String, dynamic>>.from(
          (atts as List).map((e) => Map<String, dynamic>.from(e as Map)));
    }

    return _Detail(
      claim,
      await files(claim['proof_attachment_ids']),
      await files(claim['cheque_attachment_ids']),
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs a server call, then refreshes; shows the server's own message on
  /// failure.
  Future<void> _run(Future<void> Function() action, {String? done}) async {
    setState(() => _busy = true);
    try {
      await action();
      _changed = true;
      if (done != null) _snack(done);
      _reload();
    } catch (e) {
      _snack(odooError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _call(String method) => widget.client.callKw({
        'model': kClaimModel,
        'method': method,
        'args': [
          [widget.claimId]
        ],
        'kwargs': {},
      });

  Future<void> _write(Map<String, dynamic> vals) => widget.client.callKw({
        'model': kClaimModel,
        'method': 'write',
        'args': [
          [widget.claimId],
          vals,
        ],
        'kwargs': {},
      });

  Future<bool> _confirm(String title, String message, {String action = 'Confirm'}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  // ---- student actions ---------------------------------------------------

  Future<void> _submitDraft() async {
    if (!await _confirm('Submit claim?', 'You cannot edit it after submitting.',
        action: 'Submit')) {
      return;
    }
    await _run(() => _call('action_submit'), done: 'Claim submitted.');
  }

  Future<void> _editDraft() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ClaimFormScreen(client: widget.client, claimId: widget.claimId),
      ),
    );
    if (saved == true) {
      _changed = true;
      _reload();
    }
  }

  // ---- manager actions ---------------------------------------------------

  Future<void> _approve() async {
    if (!await _confirm('Approve this claim?', 'The student will see it as approved.',
        action: 'Approve')) {
      return;
    }
    await _run(() => _call('action_approve'), done: 'Claim approved.');
  }

  Future<void> _reject() async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Reject claim', style: TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: reason,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(labelText: 'Reason (shown to the student)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (reason.text.trim().isEmpty) {
      _snack('Enter the rejection reason.');
      return;
    }
    await _run(() async {
      await _write({'reject_reason': reason.text.trim()});
      await _call('action_reject');
    }, done: 'Claim rejected.');
  }

  Future<void> _markPaid() async {
    final utr = TextEditingController();
    var payDate = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('Mark as paid', style: TextStyle(fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: utr,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Payment reference / UTR'),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: payDate,
                    firstDate: DateTime.now().subtract(const Duration(days: 365)),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setLocal(() => payDate = d);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Payment date'),
                  child: Text(DateFormat('d MMM yyyy').format(payDate)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mark paid')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (utr.text.trim().isEmpty) {
      _snack('Enter the payment reference / UTR.');
      return;
    }
    await _run(() async {
      await _write({
        'payment_reference': utr.text.trim(),
        'payment_date': DateFormat('yyyy-MM-dd').format(payDate),
      });
      await _call('action_mark_paid');
    }, done: 'Marked as paid.');
  }

  Future<void> _resetDraft() async {
    if (!await _confirm('Reset to draft?',
        'The student will be able to edit and submit this claim again.',
        action: 'Reset')) {
      return;
    }
    await _run(() => _call('action_reset_draft'), done: 'Reset to draft.');
  }

  Future<void> _saveRemarks() async {
    await _run(() => _write({'office_remarks': _remarks.text.trim()}), done: 'Remarks saved.');
  }

  // ---- attachments -----------------------------------------------------------

  Future<void> _openFile(Map<String, dynamic> att) async {
    setState(() => _busy = true);
    try {
      final rows = await widget.client.callKw({
        'model': 'ir.attachment',
        'method': 'read',
        'args': [
          [att['id']]
        ],
        'kwargs': {
          'fields': ['datas', 'name', 'mimetype']
        },
      });
      final raw = (rows as List).first['datas'];
      if (raw == null || raw == false) {
        _snack('That file is empty.');
        return;
      }
      final bytes = base64Decode(raw.toString());
      final name = odooText(att['name'], fallback: 'file');
      final mime = odooText(att['mimetype']);

      if (mime.startsWith('image/')) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
            insetPadding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain)),
                ),
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
              ],
            ),
          ),
        );
      } else {
        final dir = await getTemporaryDirectory();
        final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final file = File('${dir.path}/$safe');
        await file.writeAsBytes(bytes);
        final result = await OpenFile.open(file.path);
        if (result.type != ResultType.done) {
          _snack('Could not open the file: ${result.message}');
        }
      }
    } catch (e) {
      _snack('Could not open the file: ${odooError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---- UI ----------------------------------------------------------------------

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
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, String value) =>
      value.isEmpty ? const SizedBox.shrink() : DetailRow(label: label, value: value);

  Widget _files(String label, List<Map<String, dynamic>> list) {
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          Wrap(
            spacing: 8,
            children: [
              for (final a in list)
                ActionChip(
                  avatar: Icon(
                      odooText(a['mimetype']).startsWith('image/')
                          ? Icons.image_outlined
                          : Icons.picture_as_pdf_outlined,
                      size: 16),
                  label: Text(
                    odooText(a['name']).length > 24
                        ? '${odooText(a['name']).substring(0, 22)}…'
                        : odooText(a['name']),
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: _busy ? null : () => _openFile(a),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _date(dynamic v) {
    final d = DateTime.tryParse(odooText(v));
    return d == null ? odooText(v) : DateFormat('d MMM yyyy').format(d);
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        Navigator.of(context).pop(_changed);
        return false;
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Claim')),
        body: AppScreenBackground(
          child: FutureBuilder<_Detail>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const LoadingView();
              }
              if (snap.hasError) {
                return ErrorView(message: 'Error: ${odooError(snap.error)}');
              }
              final d = snap.data!;
              final c = d.claim;
              final state = odooText(c['state']);
              if (!_remarksLoaded) {
                _remarks.text = odooText(c['office_remarks']);
                _remarksLoaded = true;
              }

              return Stack(
                children: [
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      // ---- header ----
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              claimStateColor(state),
                              claimStateColor(state).withOpacity(0.7),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(odooText(c['name']),
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white70)),
                                  const SizedBox(height: 2),
                                  Text(odooText(c['event_name']),
                                      style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white)),
                                  const SizedBox(height: 6),
                                  Text(claimMoney(c['claim_amount'], c['currency_id']),
                                      style: const TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.22),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(kClaimStateLabels[state] ?? state,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800, color: Colors.white)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // ---- where the claim stands ----
                      AppCard(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClaimProgress(state: state),
                            const SizedBox(height: 10),
                            Text(claimStatusMessage(state),
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: claimStateColor(state))),
                          ],
                        ),
                      ),

                      if (state == 'rejected' && odooHas(c['reject_reason']))
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.dangerLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text('Rejected: ${odooText(c['reject_reason'])}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, color: AppColors.danger)),
                        ),

                      // ---- actions ----
                      ..._actions(state),

                      // ---- details ----
                      _section('Student & event', Icons.school_outlined, [
                        _row('Student', odooText(c['student_name'])),
                        _row('UID', odooText(c['student_uid'])),
                        _row('Mobile', odooText(c['mobile'])),
                        _row('Hostel', odooText(c['hostel_name'])),
                        _row('Event', odooText(c['event_name'])),
                        _row('Event date', _date(c['event_date'])),
                        _row('Submitted', odooText(c['submitted_date'])),
                      ]),
                      if (odooHas(c['description']))
                        _section('Review of the session', Icons.rate_review_outlined, [
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(odooText(c['description']),
                                style: const TextStyle(
                                    fontSize: 14, color: AppColors.textPrimary, height: 1.35)),
                          ),
                        ]),
                      _section('Travel', Icons.directions_bus_outlined, [
                        _row('Mode', _modes[odooText(c['travel_mode'])] ?? odooText(c['travel_mode'])),
                        _row('From', odooText(c['travel_from'])),
                        _row('To', odooText(c['travel_to'])),
                        _row('Amount', claimMoney(c['claim_amount'], c['currency_id'])),
                        _files('Proof of payment', d.proofs),
                      ]),
                      _section('Bank details', Icons.account_balance_outlined, [
                        _row('Account holder', odooText(c['bank_account_holder'])),
                        _row('Account number', odooText(c['bank_account_number'])),
                        _row('Bank', odooText(c['bank_name'])),
                        _row('Branch', odooText(c['bank_branch'])),
                        _row('IFSC', odooText(c['bank_ifsc'])),
                        _files('Cancelled cheque / passbook', d.cheques),
                      ]),
                      if (state == 'approved' || state == 'paid' || state == 'rejected')
                        _section('Office', Icons.admin_panel_settings_outlined, [
                          _row('Decision by', odooText(c['approved_by'])),
                          _row('Decision on', odooText(c['approved_date'])),
                          _row('Payment date', _date(c['payment_date'])),
                          _row('Payment reference', odooText(c['payment_reference'])),
                          if (!widget.isStaff) _row('Remarks', odooText(c['office_remarks'])),
                        ]),
                      if (widget.isStaff)
                        _section('Office remarks', Icons.edit_note_outlined, [
                          const SizedBox(height: 6),
                          TextField(
                            controller: _remarks,
                            minLines: 2,
                            maxLines: 5,
                            decoration: const InputDecoration(
                                hintText: 'Internal notes about this claim', isDense: true),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: _busy ? null : _saveRemarks,
                              icon: const Icon(Icons.save_outlined, size: 18),
                              label: const Text('Save remarks'),
                            ),
                          ),
                        ]),
                    ],
                  ),
                  if (_busy)
                    const Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: LinearProgressIndicator(minHeight: 3),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Buttons that apply to this claim's state and the viewer's role.
  List<Widget> _actions(String state) {
    final buttons = <Widget>[];

    Widget btn(String label, IconData icon, VoidCallback onTap, {Color? color, bool outlined = false}) {
      final style = color == null ? null : (outlined
          ? OutlinedButton.styleFrom(foregroundColor: color, side: BorderSide(color: color))
          : ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white));
      return outlined
          ? OutlinedButton.icon(
              onPressed: _busy ? null : onTap, icon: Icon(icon, size: 18), label: Text(label), style: style)
          : ElevatedButton.icon(
              onPressed: _busy ? null : onTap, icon: Icon(icon, size: 18), label: Text(label), style: style);
    }

    if (state == 'draft') {
      buttons.add(btn('Submit claim', Icons.send_outlined, _submitDraft));
      buttons.add(btn('Edit', Icons.edit_outlined, _editDraft, color: AppColors.primaryDark, outlined: true));
    }
    if (widget.isManager) {
      if (state == 'submitted') {
        buttons.add(btn('Approve', Icons.check_circle_outline, _approve, color: AppColors.success));
        buttons.add(btn('Reject', Icons.cancel_outlined, _reject, color: AppColors.danger, outlined: true));
      }
      if (state == 'approved') {
        buttons.add(btn('Mark as paid', Icons.payments_outlined, _markPaid, color: AppColors.success));
      }
      if (state == 'submitted' || state == 'rejected') {
        buttons.add(btn('Reset to draft', Icons.undo_outlined, _resetDraft,
            color: AppColors.warning, outlined: true));
      }
    }
    if (buttons.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Wrap(spacing: 10, runSpacing: 10, children: buttons),
      ),
    ];
  }
}
