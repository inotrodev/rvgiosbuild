import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:untitled/services/app_config.dart';
import 'package:http/http.dart' as http;
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// "My Transactions" — the logged-in student's invoices (account.move,
/// Odoo 13) split into Paid / Unpaid tabs.
///
/// The student is matched to their invoices via the standard Odoo link
/// res.users -> partner_id -> account.move.partner_id (the "Customer"
/// field on the Account Entry form), since account.move itself has no
/// direct user field. Only posted customer-facing entries are shown
/// (Invoices, Credit Notes, Sales Receipts) — draft/cancelled entries and
/// vendor bills are left out as those aren't "my" transactions.
class MyTransactionsScreen extends StatefulWidget {
  final OdooClient client;

  const MyTransactionsScreen({Key? key, required this.client}) : super(key: key);

  @override
  _MyTransactionsScreenState createState() => _MyTransactionsScreenState();
}

class _MyTransactionsScreenState extends State<MyTransactionsScreen> {
  late Future<List<dynamic>> _transactionsFuture;
  final Set<int> _downloadingIds = {};

  @override
  void initState() {
    super.initState();
    _transactionsFuture = _fetchTransactions();
  }

  bool _isPaidState(String? state) {
    return state == 'paid' || state == 'in_payment';
  }

  Future<List<dynamic>> _fetchTransactions() async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) {
      throw Exception('No active session');
    }

    // Resolve the res.partner linked to the logged-in user — that partner
    // is the "Customer" on their invoices.
    final userResponse = await widget.client.callKw({
      'model': 'res.users',
      'method': 'read',
      'args': [
        [userId]
      ],
      'kwargs': {
        'fields': ['partner_id'],
      },
    });

    if (userResponse.isEmpty || userResponse[0]['partner_id'] == false) {
      return [];
    }
    final partnerId = (userResponse[0]['partner_id'] as List)[0];

    final response = await widget.client.callKw({
      'model': 'account.move',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['partner_id', '=', partnerId],
          ['type', 'in', ['out_invoice', 'out_refund', 'out_receipt']],
          ['state', '=', 'posted'],
        ],
        'fields': [
          'name',
          'ref',
          'type',
          'invoice_date',
          'invoice_date_due',
          'amount_total',
          'amount_residual',
          'invoice_payment_state',
          'currency_id',
          'payment_link',
        ],
        'order': 'invoice_date desc, id desc',
        'limit': 200,
      },
    });

    return response;
  }

  String _statusLabel(String? state) {
    switch (state) {
      case 'paid':
        return 'Paid';
      case 'in_payment':
        return 'In Payment';
      case 'partial':
        return 'Partially Paid';
      case 'not_paid':
        return 'Not Paid';
      case 'reversed':
        return 'Reversed';
      default:
        return (state ?? 'Unknown').replaceAll('_', ' ');
    }
  }

  String _typeLabel(dynamic type) {
    switch (type) {
      case 'out_invoice':
        return 'Invoice';
      case 'out_refund':
        return 'Credit Note';
      case 'out_receipt':
        return 'Receipt';
      default:
        return odooLabel(type, fallback: '-');
    }
  }

  String _amount(dynamic value, dynamic currency) {
    double amount = 0;
    if (value is num) amount = value.toDouble();
    String code = '';
    if (currency is List && currency.length > 1) {
      code = currency[1].toString();
    }
    final formatted = amount.toStringAsFixed(2);
    return code.isNotEmpty ? '$code $formatted' : formatted;
  }

  /// Odoo 13 ships two invoice print templates; which one a given database
  /// exposes at `/report/pdf/...` can differ, so each is tried in turn.
  static const List<String> _invoiceReportNames = [
    'account.report_invoice_with_payments',
    'account.report_invoice',
  ];

  Future<void> _downloadInvoice(Map<String, dynamic> record) async {
    final int moveId = record['id'];
    setState(() => _downloadingIds.add(moveId));
    try {
      final url = '${AppConfig.baseUrl}/report/pdf/${_invoiceReportNames.first}/$moveId';

      if (kIsWeb) {
        // dart:io's File has no web implementation at all, so the
        // fetch-bytes-and-write-to-disk flow below silently can't work
        // on web — that's why downloads were failing there. The app is
        // hosted on the same origin as the Odoo server, so the browser
        // already carries the session cookie; just let it open/download
        // the PDF directly instead.
        final launched = await launchUrl(Uri.parse(url), webOnlyWindowName: '_blank');
        if (!launched) throw Exception('Could not open the invoice PDF');
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final sessionString = prefs.getString('odoo_session');
      if (sessionString == null) throw Exception('No session found');
      final session = OdooSession.fromJson(jsonDecode(sessionString));

      http.Response? pdfResponse;
      String lastProblem = 'Download failed';
      for (final reportName in _invoiceReportNames) {
        final response = await http.get(
          Uri.parse('${AppConfig.baseUrl}/report/pdf/$reportName/$moveId'),
          headers: {'Cookie': 'session_id=${session.id}'},
        );
        final contentType = (response.headers['content-type'] ?? '').toLowerCase();
        // A 200 that isn't a PDF is Odoo's login/error page — the session
        // is no longer valid or access was denied — not a real invoice.
        if (response.statusCode == 200 && contentType.contains('pdf')) {
          pdfResponse = response;
          break;
        }
        lastProblem = response.statusCode == 200
            ? 'Server did not return a PDF (session expired or access denied)'
            : 'Download failed (${response.statusCode})';
      }
      if (pdfResponse == null) throw Exception(lastProblem);

      // App-private documents dir — always writable (no storage
      // permission) and FileProvider-shareable, unlike the external dir
      // that newer Android versions restrict.
      final directory = await getApplicationDocumentsDirectory();
      final safeName = odooText(record['name'], fallback: 'invoice_$moveId')
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
      final file = File('${directory.path}/$safeName.pdf');
      await file.writeAsBytes(pdfResponse.bodyBytes);

      final result = await OpenFile.open(file.path, type: 'application/pdf');
      if (result.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.type == ResultType.noAppToOpen
                ? 'Invoice saved, but no PDF viewer app is installed to open it.'
                : 'Invoice saved but could not be opened: ${result.message}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not download invoice: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _downloadingIds.remove(moveId));
      }
    }
  }

  /// Opens the invoice's `payment_link` (a custom field on `account.move`
  /// carrying a ready-made payment URL) in the browser/payment app, so
  /// the student can pay a due invoice directly from the list.
  Future<void> _payInvoice(Map<String, dynamic> record) async {
    final link = record['payment_link'];
    if (link == null || link == false || link.toString().trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No payment link is available for this invoice yet.')),
        );
      }
      return;
    }

    final uri = Uri.tryParse(link.toString());
    final launched = uri != null && await launchUrl(uri, webOnlyWindowName: '_blank');
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the payment link.')),
      );
    }
  }

  Widget _buildList(List<dynamic> records, {required bool emptyIsGood}) {
    if (records.isEmpty) {
      return EmptyState(
        message: emptyIsGood ? 'No outstanding dues 🎉' : 'No paid transactions yet',
        icon: emptyIsGood ? Icons.receipt_long_outlined : Icons.check_circle_outline,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      itemCount: records.length,
      itemBuilder: (context, index) {
        final record = records[index] as Map<String, dynamic>;
        final paymentState = record['invoice_payment_state'] as String?;
        final moveId = record['id'] as int;
        final isDownloading = _downloadingIds.contains(moveId);

        return AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.statusColor(paymentState).withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.receipt_long_outlined,
                    color: AppColors.statusColor(paymentState), size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            odooText(record['name'], fallback: 'Untitled'),
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        StatusPill(label: _statusLabel(paymentState)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Empty Odoo fields arrive as `false`, which used to be
                    // printed verbatim — odooText turns them into blanks.
                    DetailRow(
                      icon: Icons.calendar_today_outlined,
                      label: 'Date',
                      value: odooText(record['invoice_date'], fallback: '-'),
                    ),
                    if (odooHas(record['invoice_date_due']))
                      DetailRow(
                        icon: Icons.event_busy_outlined,
                        label: 'Due Date',
                        value: odooText(record['invoice_date_due']),
                      ),
                    DetailRow(
                      icon: Icons.description_outlined,
                      label: 'Type',
                      value: _typeLabel(record['type']),
                    ),
                    if (odooHas(record['ref']))
                      DetailRow(
                        icon: Icons.tag_outlined,
                        label: 'Reference',
                        value: odooText(record['ref']),
                      ),
                    DetailRow(
                      icon: Icons.payments_outlined,
                      label: 'Total',
                      value: _amount(record['amount_total'], record['currency_id']),
                    ),
                    if (paymentState == 'partial')
                      DetailRow(
                        icon: Icons.check_circle_outline,
                        label: 'Paid',
                        value: _amount(
                          ((record['amount_total'] as num?) ?? 0) -
                              ((record['amount_residual'] as num?) ?? 0),
                          record['currency_id'],
                        ),
                      ),
                    if (!_isPaidState(paymentState))
                      DetailRow(
                        icon: Icons.error_outline,
                        label: 'Balance Due',
                        value: _amount(record['amount_residual'], record['currency_id']),
                      ),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (!_isPaidState(paymentState))
                          ElevatedButton.icon(
                            onPressed: () => _payInvoice(record),
                            icon: const Icon(Icons.payment_outlined, size: 16),
                            label: const Text('Pay Now'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.success,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: isDownloading ? null : () => _downloadInvoice(record),
                          icon: isDownloading
                              ? const SizedBox(
                                  height: 14,
                                  width: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.download_outlined, size: 16),
                          label: Text(isDownloading ? 'Downloading...' : 'Download Invoice'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My Transactions'),
          bottom: const TabBar(
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'Unpaid'),
              Tab(text: 'Paid'),
            ],
          ),
        ),
        body: AppScreenBackground(
          child: FutureBuilder<List<dynamic>>(
            future: _transactionsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LoadingView(label: 'Loading your transactions...');
              } else if (snapshot.hasError) {
                return ErrorView(message: 'Error: ${snapshot.error}');
              }

              final records = snapshot.data ?? [];
              final unpaid = records
                  .cast<Map<String, dynamic>>()
                  .where((r) => !_isPaidState(r['invoice_payment_state'] as String?))
                  .toList();
              final paid = records
                  .cast<Map<String, dynamic>>()
                  .where((r) => _isPaidState(r['invoice_payment_state'] as String?))
                  .toList();

              return TabBarView(
                children: [
                  _buildList(unpaid, emptyIsGood: true),
                  _buildList(paid, emptyIsGood: false),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
