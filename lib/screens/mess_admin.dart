import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/daily_menu.dart';
import 'package:untitled/screens/mess_dues.dart';
import 'package:untitled/screens/mess_feedback.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class _StudentBalance {
  final int tokenBalance;
  final double walletBalance;
  final List<dynamic> recentOrders;

  const _StudentBalance({
    required this.tokenBalance,
    required this.walletBalance,
    required this.recentOrders,
  });
}

class _CategoryCount {
  final String label;
  final int count;
  const _CategoryCount(this.label, this.count);
}

class _ReportData {
  final List<_CategoryCount> ordersByDay;
  final List<_CategoryCount> topProducts;
  final int totalOrders;
  final int cancelledOrders;

  const _ReportData({
    required this.ordersByDay,
    required this.topProducts,
    required this.totalOrders,
    required this.cancelledOrders,
  });
}

/// Mess Admin — order-day operations, student wallet/token lookup +
/// manual credit, menu management, and basic reporting for the Lunch
/// module, built directly against your confirmed `lunch`/`lunch_coupon`
/// schema (same source as the student-facing Mess screen).
///
/// Gated on [RoleHelper.isMessAdmin] by the caller — this screen itself
/// doesn't re-check access.
class MessAdminScreen extends StatefulWidget {
  final OdooClient client;

  const MessAdminScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<MessAdminScreen> createState() => _MessAdminScreenState();
}

class _MessAdminScreenState extends State<MessAdminScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  late Future<List<dynamic>> _todayOrdersFuture;
  late Future<List<dynamic>> _productsFuture;
  late Future<List<dynamic>> _categoriesFuture;
  late Future<List<dynamic>> _suppliersFuture;
  late Future<_ReportData> _reportFuture;

  final Set<int> _processingOrderIds = {};
  String? _bulkCancellingMeal;
  bool _bulkCancellingStudentOrders = false;

  final TextEditingController _todayOrdersSearchController = TextEditingController();
  String _todayOrdersQuery = '';
  String _genderFilter = 'all'; // all / male / female

  final TextEditingController _studentSearchController = TextEditingController();
  List<dynamic> _studentResults = [];
  bool _searchingStudents = false;
  dynamic _selectedStudent;
  Future<_StudentBalance>? _selectedStudentBalanceFuture;

  static const List<Color> _palette = [
    Color(0xFF8B5CF6),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFF3B82F6),
    Color(0xFF06B6D4),
    Color(0xFFEC4899),
  ];
  Color _paletteColor(int i) => _palette[i % _palette.length];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 7, vsync: this);
    _todayOrdersFuture = _fetchTodayOrders();
    _productsFuture = _fetchProducts();
    _categoriesFuture = _fetchCategories();
    _suppliersFuture = _fetchSuppliers();
    _reportFuture = _fetchReport();
    _studentSearchController.addListener(_onSearchChanged);
    _todayOrdersSearchController.addListener(() {
      setState(() => _todayOrdersQuery = _todayOrdersSearchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _studentSearchController.dispose();
    _todayOrdersSearchController.dispose();
    super.dispose();
  }

  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  bool _has(dynamic v) => _val(v).isNotEmpty;

  String _price(dynamic value) {
    double amount = 0;
    if (value is num) amount = value.toDouble();
    return '₹${amount.toStringAsFixed(2)}';
  }

  DateTime? _parse(dynamic v) {
    if (v == null || v == false) return null;
    return DateTime.tryParse(v.toString());
  }

  String _formatDate(dynamic v) {
    final d = _parse(v);
    if (d == null) return '';
    return DateFormat('dd MMM yy').format(d);
  }

  // ---------------------------------------------------------------------
  // TODAY'S ORDERS
  // ---------------------------------------------------------------------

  Future<List<dynamic>> _fetchTodayOrders() async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final response = await widget.client.callKw({
      'model': 'lunch.order',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['date', '=', today]
        ],
        'fields': [
          'student_id',
          'student_code',
          'product_id',
          'state',
          'quantity',
          'coupon_used_amount',
          'wallet_used_amount',
        ],
        'order': 'product_id, student_code',
        // Bumped from 500 — a full hostel's lunch+dinner orders for one
        // day can exceed that.
        'limit': 1200,
      },
    });

    // `lunch.order` only carries the student's name/code — mobile number
    // and gender live on `student.student`, so look them up in one batch
    // and attach them to each order row for display + the gender filter.
    final studentIds = <int>{};
    for (final o in response) {
      final s = o['student_id'];
      if (s is List && s.isNotEmpty && s[0] is int) studentIds.add(s[0] as int);
    }
    if (studentIds.isNotEmpty) {
      try {
        final students = await widget.client.callKw({
          'model': 'student.student',
          'method': 'search_read',
          'args': [],
          'kwargs': {
            'domain': [
              ['id', 'in', studentIds.toList()]
            ],
            'fields': ['id', 'student_mobile_no', 'gender'],
            'limit': 2000,
          },
        });
        final byId = <int, dynamic>{for (final s in students) s['id'] as int: s};
        for (final o in response) {
          final s = o['student_id'];
          if (s is List && s.isNotEmpty) {
            final info = byId[s[0]];
            if (info != null) {
              o['student_mobile'] = info['student_mobile_no'];
              o['student_gender'] = info['gender'];
            }
          }
        }
      } catch (e) {
        // Mobile/gender are enrichment only — never block the orders list.
        print('Error fetching student mobile/gender: $e');
      }
    }
    return response;
  }

  /// Normalises a gender value (whatever casing/label the selection uses)
  /// to 'male' / 'female' / 'other' for the filter.
  String _genderKey(dynamic v) {
    final g = _val(v).toLowerCase();
    if (g.isEmpty) return 'other';
    if (g.startsWith('f')) return 'female';
    if (g.startsWith('m')) return 'male';
    return 'other';
  }

  void _refreshTodayOrders() {
    setState(() => _todayOrdersFuture = _fetchTodayOrders());
  }

  Future<void> _updateOrderState(int orderId, String method) async {
    setState(() => _processingOrderIds.add(orderId));
    try {
      await widget.client.callKw({
        'model': 'lunch.order',
        'method': method,
        'args': [
          [orderId]
        ],
        'kwargs': {},
      });
      _refreshTodayOrders();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update order: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _processingOrderIds.remove(orderId));
    }
  }

  /// "Mark Delivered" writes the state directly rather than calling the
  /// Lunch Coupon module's `action_confirm` — that override has two bugs
  /// as currently written: it tries to consume a *second* token/wallet
  /// charge on top of the one already taken at order time
  /// (`action_order` -> `_process_payment`), and it sets the state back
  /// to 'ordered' instead of 'confirmed'. Bypassing it avoids both,
  /// since payment was already correctly handled when the order was
  /// placed.
  Future<void> _markDelivered(int orderId) async {
    setState(() => _processingOrderIds.add(orderId));
    try {
      await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'write',
        'args': [
          [orderId],
          {'state': 'confirmed'}
        ],
        'kwargs': {},
      });
      _refreshTodayOrders();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update order: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _processingOrderIds.remove(orderId));
    }
  }

  Future<void> _cancelOrderAdmin(int orderId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Cancel Order', style: TextStyle(fontWeight: FontWeight.w800)),
        content: const Text('Cancel this student\'s order?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep')),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Cancel Order'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _updateOrderState(orderId, 'action_cancel');
  }

  /// End-of-service cleanup: a student who ordered but never actually
  /// got served has no other way to leave a clean record — this bulk
  /// action moves every not-yet-delivered order for a meal (LUNCH or
  /// DINNER) straight to 'cancelled' via the same `action_cancel` used
  /// for single-order cancellation, so any token/wallet amount already
  /// taken is refunded the same way, and the order still exists as a
  /// record (marked cancelled) rather than just being left dangling in
  /// 'ordered'/'accepted' indefinitely.
  Future<void> _cancelNoShows(String mealName, List<dynamic> pendingOrders) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('Cancel $mealName No-Shows', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
            'This will cancel ${pendingOrders.length} order${pendingOrders.length == 1 ? '' : 's'} that '
            'haven\'t been marked Delivered yet, and refund any token/wallet amount already taken. '
            'Only do this once $mealName service has actually ended.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Not Yet')),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Cancel No-Shows'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _bulkCancellingMeal = mealName);
    try {
      final ids = pendingOrders.map((o) => o['id'] as int).toList();
      await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'action_cancel',
        'args': [ids],
        'kwargs': {},
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${ids.length} $mealName order${ids.length == 1 ? '' : 's'} cancelled')),
        );
      }
      _refreshTodayOrders();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not cancel no-shows: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _bulkCancellingMeal = null);
    }
  }

  Widget _buildTodayOrdersTab() {
    return FutureBuilder<List<dynamic>>(
      future: _todayOrdersFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading today\'s orders...');
        } else if (snapshot.hasError) {
          return ErrorView(message: 'Error: ${snapshot.error}');
        }
        final orders = snapshot.data ?? [];

        // Cancelled orders shouldn't count toward "who's actually eating
        // today" — only active ones.
        var activeOrders = orders.where((o) => o['state'] != 'cancelled').toList();

        if (_genderFilter != 'all') {
          activeOrders =
              activeOrders.where((o) => _genderKey(o['student_gender']) == _genderFilter).toList();
        }

        if (_todayOrdersQuery.isNotEmpty) {
          activeOrders = activeOrders.where((o) {
            final name = _val(o['student_id']).toLowerCase();
            final code = _val(o['student_code']).toLowerCase();
            final mobile = _val(o['student_mobile']).toLowerCase();
            return name.contains(_todayOrdersQuery) ||
                code.contains(_todayOrdersQuery) ||
                mobile.contains(_todayOrdersQuery);
          }).toList();
        }

        final Map<String, List<dynamic>> grouped = {};
        for (final o in activeOrders) {
          final product = _val(o['product_id']).isEmpty ? 'Other' : _val(o['product_id']);
          grouped.putIfAbsent(product, () => []).add(o);
        }
        final lunchCount = grouped['LUNCH']?.length ?? 0;
        final dinnerCount = grouped['DINNER']?.length ?? 0;
        // Anything that isn't exactly LUNCH/DINNER (other meal products,
        // if any exist) still counts toward the total.
        final otherCount = activeOrders.length - lunchCount - dinnerCount;

        return RefreshIndicator(
          onRefresh: () async {
            _refreshTodayOrders();
            await _todayOrdersFuture;
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              const Text('Today',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
              const SizedBox(height: 10),
              TextField(
                controller: _todayOrdersSearchController,
                decoration: InputDecoration(
                  hintText: 'Search by student name or code',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _todayOrdersQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => _todayOrdersSearchController.clear(),
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                ),
              ),
              const SizedBox(height: 10),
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
                        selected: _genderFilter == g[0],
                        color: AppColors.primary,
                        onTap: () => setState(() => _genderFilter = g[0]),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _balanceTile('Taking Lunch', '$lunchCount', Icons.wb_sunny_outlined,
                        const [Color(0xFFFBBF24), Color(0xFFD97706)]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _balanceTile('Taking Dinner', '$dinnerCount', Icons.nightlight_outlined,
                        const [Color(0xFF6366F1), Color(0xFF4338CA)]),
                  ),
                ],
              ),
              if (otherCount > 0) ...[
                const SizedBox(height: 12),
                _balanceTile('Other Items', '$otherCount', Icons.fastfood_outlined,
                    const [Color(0xFF10B981), Color(0xFF047857)]),
              ],
              const SizedBox(height: 20),
              if (activeOrders.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: EmptyState(
                    message: _todayOrdersQuery.isNotEmpty
                        ? 'No orders match "${_todayOrdersSearchController.text.trim()}"'
                        : 'No orders placed today yet',
                    icon: Icons.today_outlined,
                  ),
                )
              else
                ...grouped.entries.map((entry) {
                  final pending = entry.value.where((o) => o['state'] != 'confirmed').toList();
                  final isMealItem = entry.key == 'LUNCH' || entry.key == 'DINNER';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppSectionBanner(
                        title: '${entry.key} (${entry.value.length})',
                        icon: Icons.restaurant_outlined,
                        margin: const EdgeInsets.only(bottom: 12),
                      ),
                      if (isMealItem && pending.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton.icon(
                              onPressed: _bulkCancellingMeal == entry.key
                                  ? null
                                  : () => _cancelNoShows(entry.key, pending),
                              icon: _bulkCancellingMeal == entry.key
                                  ? const SizedBox(
                                      height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.event_busy_outlined, size: 15, color: AppColors.danger),
                              label: Text(
                                  'Cancel ${pending.length} No-Show${pending.length == 1 ? '' : 's'}',
                                  style: const TextStyle(color: AppColors.danger)),
                              style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.danger)),
                            ),
                          ),
                        ),
                      ...entry.value.map((order) => _buildOrderRow(order)),
                    ],
                  );
                }),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOrderRow(dynamic order) {
    final orderId = order['id'] as int;
    final state = order['state'] as String?;
    final isProcessing = _processingOrderIds.contains(orderId);
    final studentName = _val(order['student_id']);
    final couponAmt = (order['coupon_used_amount'] as num?)?.toDouble() ?? 0;
    final walletAmt = (order['wallet_used_amount'] as num?)?.toDouble() ?? 0;

    return AppCard(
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
                        studentName.isEmpty ? 'Unknown student' : studentName,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                      ),
                    ),
                    if ((state ?? '').isNotEmpty) StatusPill(label: state!),
                  ],
                ),
                if (_has(order['student_code'])) ...[
                  const SizedBox(height: 2),
                  Text('Code: ${_val(order['student_code'])}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
                if (_has(order['student_mobile'])) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(Icons.phone_outlined, size: 13, color: AppColors.textSecondary),
                      const SizedBox(width: 4),
                      Text(_val(order['student_mobile']),
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ],
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  couponAmt > 0
                      ? 'Paid: Token${walletAmt > 0 ? ' + ${_price(walletAmt)}' : ''}'
                      : walletAmt > 0
                          ? 'Paid: ${_price(walletAmt)} (wallet)'
                          : 'Not yet paid',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                if (!isProcessing)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (state == 'ordered')
                        OutlinedButton.icon(
                          onPressed: () => _updateOrderState(orderId, 'action_accepted'),
                          icon: const Icon(Icons.check_circle_outline, size: 15),
                          label: const Text('Mark Accepted'),
                        ),
                      if (state == 'accepted')
                        ElevatedButton.icon(
                          onPressed: () => _markDelivered(orderId),
                          icon: const Icon(Icons.done_all_outlined, size: 15),
                          label: const Text('Mark Delivered'),
                          style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.success, foregroundColor: Colors.white),
                        ),
                      if (state != 'cancelled' && state != 'confirmed')
                        OutlinedButton.icon(
                          onPressed: () => _cancelOrderAdmin(orderId),
                          icon: const Icon(Icons.close, size: 15, color: AppColors.danger),
                          label: const Text('Cancel', style: TextStyle(color: AppColors.danger)),
                          style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.danger)),
                        ),
                    ],
                  )
                else
                  const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // STUDENTS — wallet/token lookup + manual credit
  // ---------------------------------------------------------------------

  void _onSearchChanged() {
    final q = _studentSearchController.text.trim();
    if (q.length < 2) {
      setState(() => _studentResults = []);
      return;
    }
    _searchStudents(q);
  }

  Future<void> _searchStudents(String query) async {
    setState(() => _searchingStudents = true);
    try {
      final response = await widget.client.callKw({
        'model': 'student.student',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            '|',
            ['student_name', 'ilike', query],
            ['student_code', 'ilike', query],
          ],
          'fields': [
            'id',
            'student_name',
            'student_code',
            'user_id',
            'hostel_name',
            'room_no',
            'student_mobile_no',
            'gender'
          ],
          'limit': 20,
        },
      });
      if (mounted) setState(() => _studentResults = response);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Search failed: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _searchingStudents = false);
    }
  }

  Future<_StudentBalance> _fetchStudentBalance(int resUserId) async {
    final tokenBalanceRaw = await widget.client.callKw({
      'model': 'lunch.meal.coupon',
      'method': 'get_coupon_balance',
      'args': [resUserId],
      'kwargs': {},
    });

    final cashmoves = await widget.client.callKw({
      'model': 'lunch.cashmove',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['user_id', '=', resUserId]
        ],
        'fields': ['amount'],
        'limit': 2000,
      },
    });
    double wallet = 0;
    for (final m in cashmoves) {
      final a = m['amount'];
      if (a is num) wallet += a.toDouble();
    }

    final orders = await widget.client.callKw({
      'model': 'lunch.order',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['user_id', '=', resUserId]
        ],
        'fields': ['product_id', 'date', 'state'],
        'order': 'date desc, id desc',
        'limit': 20,
      },
    });

    return _StudentBalance(
      tokenBalance: (tokenBalanceRaw as num).toInt(),
      walletBalance: wallet,
      recentOrders: orders,
    );
  }

  void _selectStudent(dynamic student) {
    final userIdField = student['user_id'];
    final resUserId = (userIdField is List && userIdField.isNotEmpty) ? userIdField[0] as int : null;
    setState(() {
      _selectedStudent = student;
      _selectedStudentBalanceFuture = resUserId != null ? _fetchStudentBalance(resUserId) : null;
      _studentResults = [];
      _studentSearchController.clear();
    });
  }

  Future<void> _creditWallet() async {
    final student = _selectedStudent;
    if (student == null) return;
    final userIdField = student['user_id'];
    final resUserId = (userIdField is List && userIdField.isNotEmpty) ? userIdField[0] as int : null;
    if (resUserId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This student has no linked login (user_id) to credit')),
      );
      return;
    }

    final amountController = TextEditingController();
    final noteController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('Credit ${_val(student['student_name'])}\'s Wallet',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amountController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount', prefixText: '₹ '),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteController,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
            child: const Text('Credit'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final amount = double.tryParse(amountController.text.trim());
    if (amount == null || amount <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid amount')));
      }
      return;
    }

    try {
      final note = noteController.text.trim();
      await widget.client.callKw({
        'model': 'lunch.cashmove',
        'method': 'create',
        'args': [
          {
            'user_id': resUserId,
            'amount': amount,
            'description': 'Manual credit by mess admin${note.isEmpty ? '' : ': $note'}',
          }
        ],
        'kwargs': {},
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Wallet credited')));
        setState(() => _selectedStudentBalanceFuture = _fetchStudentBalance(resUserId));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not credit wallet: ${friendlyError(e)}')),
        );
      }
    }
  }

  /// Ensures every day in a chosen range (e.g. a week or month the
  /// student will be away) ends up with a 'cancelled' LUNCH and DINNER
  /// record — not just cancelling orders that already exist, but also
  /// creating a placeholder 'cancelled' record (via create() then
  /// action_cancel, same as the student's own Skip Meal button) for any
  /// day/meal that has no order at all, so the whole range has a
  /// complete, auditable "not eating" trail even for days nobody ever
  /// touched the app.
  Future<void> _bulkCancelStudentOrders() async {
    final student = _selectedStudent;
    if (student == null) return;
    final userIdField = student['user_id'];
    final resUserId = (userIdField is List && userIdField.isNotEmpty) ? userIdField[0] as int : null;
    if (resUserId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This student has no linked login (user_id) to cancel orders for')),
      );
      return;
    }

    DateTime? fromDate;
    DateTime? toDate;
    final range = await showDialog<List<DateTime>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickFrom() async {
            final picked = await showDatePicker(
              context: context,
              initialDate: fromDate ?? DateTime.now(),
              firstDate: DateTime.now().subtract(const Duration(days: 1)),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (picked != null) {
              setDialogState(() {
                fromDate = picked;
                if (toDate != null && toDate!.isBefore(fromDate!)) toDate = fromDate;
              });
            }
          }

          Future<void> pickTo() async {
            final picked = await showDatePicker(
              context: context,
              initialDate: toDate ?? fromDate ?? DateTime.now(),
              firstDate: fromDate ?? DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (picked != null) setDialogState(() => toDate = picked);
          }

          void applyPreset(int days) {
            final now = DateTime.now();
            setDialogState(() {
              fromDate = now;
              toDate = now.add(Duration(days: days));
            });
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text('Mark ${_val(student['student_name'])} Absent',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('For every day in the range below: cancels any existing order (refunding any '
                    'token/wallet amount taken), and creates a cancelled "no order" record for LUNCH/DINNER '
                    'on any day that has none at all.'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(label: const Text('Next 7 Days'), onPressed: () => applyPreset(7)),
                    ActionChip(label: const Text('Next 30 Days'), onPressed: () => applyPreset(30)),
                  ],
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: Text(fromDate == null ? 'From Date' : DateFormat('dd MMM yyyy').format(fromDate!)),
                  onTap: pickFrom,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: Text(toDate == null ? 'To Date' : DateFormat('dd MMM yyyy').format(toDate!)),
                  onTap: fromDate == null ? null : pickTo,
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: (fromDate != null && toDate != null)
                    ? () => Navigator.of(context).pop([fromDate!, toDate!])
                    : null,
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                child: const Text('Find Orders'),
              ),
            ],
          );
        },
      ),
    );
    if (range == null) return;

    final fromDateOnly = DateTime(range[0].year, range[0].month, range[0].day);
    final toDateOnly = DateTime(range[1].year, range[1].month, range[1].day);
    final fromStr = DateFormat('yyyy-MM-dd').format(fromDateOnly);
    final toStr = DateFormat('yyyy-MM-dd').format(toDateOnly);

    setState(() => _bulkCancellingStudentOrders = true);
    try {
      // Every existing order for this student across the range,
      // regardless of state — used to know which (date, meal) slots
      // already have a record at all.
      final existing = await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['user_id', '=', resUserId],
            ['date', '>=', fromStr],
            ['date', '<=', toStr],
          ],
          'fields': ['id', 'date', 'product_id', 'state'],
          'limit': 1000,
        },
      });

      final covered = <String>{};
      final toCancelIds = <int>[];
      for (final o in (existing as List)) {
        final dateStr = _val(o['date']);
        final mealName = _val(o['product_id']).toUpperCase();
        if (dateStr.isEmpty || mealName.isEmpty) continue;
        covered.add('$dateStr|$mealName');
        if (o['state'] != 'cancelled' && o['state'] != 'confirmed') {
          toCancelIds.add(o['id'] as int);
        }
      }

      // Resolve one representative LUNCH/DINNER product to attach
      // placeholder records to, same lookup the student's own Skip
      // Meal button uses.
      final products = await _productsFuture;
      dynamic lunchProduct;
      dynamic dinnerProduct;
      for (final p in products) {
        final n = _val(p['name']).toUpperCase();
        if (n == 'LUNCH') lunchProduct ??= p;
        if (n == 'DINNER') dinnerProduct ??= p;
      }

      final createPayloads = <Map<String, dynamic>>[];
      for (var d = fromDateOnly; !d.isAfter(toDateOnly); d = d.add(const Duration(days: 1))) {
        final dateStr = DateFormat('yyyy-MM-dd').format(d);
        if (lunchProduct != null && !covered.contains('$dateStr|LUNCH')) {
          createPayloads.add({
            'product_id': lunchProduct['id'],
            'user_id': resUserId,
            'date': dateStr,
            'note': 'No order — marked absent by mess admin',
          });
        }
        if (dinnerProduct != null && !covered.contains('$dateStr|DINNER')) {
          createPayloads.add({
            'product_id': dinnerProduct['id'],
            'user_id': resUserId,
            'date': dateStr,
            'note': 'No order — marked absent by mess admin',
          });
        }
      }

      if (toCancelIds.isEmpty && createPayloads.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Every day in this range already has a cancelled record')),
          );
        }
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('Confirm', style: TextStyle(fontWeight: FontWeight.w800)),
          content: Text(
              'This will cancel ${toCancelIds.length} existing order${toCancelIds.length == 1 ? '' : 's'} and '
              'create ${createPayloads.length} "no order" record${createPayloads.length == 1 ? '' : 's'} for '
              'days with none, covering $fromStr to $toStr.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('No')),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;

      final allCancelIds = List<int>.from(toCancelIds);
      if (createPayloads.isNotEmpty) {
        final newIds = await widget.client.callKw({
          'model': 'lunch.order',
          'method': 'create',
          'args': [createPayloads],
          'kwargs': {},
        });
        if (newIds is List) {
          allCancelIds.addAll(newIds.map((id) => id as int));
        } else if (newIds is int) {
          allCancelIds.add(newIds);
        }
      }

      if (allCancelIds.isNotEmpty) {
        await widget.client.callKw({
          'model': 'lunch.order',
          'method': 'action_cancel',
          'args': [allCancelIds],
          'kwargs': {},
        });
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Done — ${toCancelIds.length} cancelled, ${createPayloads.length} filled in')),
        );
        setState(() => _selectedStudentBalanceFuture = _fetchStudentBalance(resUserId));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not complete: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _bulkCancellingStudentOrders = false);
    }
  }

  Widget _buildStudentsTab() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _studentSearchController,
            decoration: InputDecoration(
              hintText: 'Search student by name or code',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchingStudents
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                          height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          if (_studentResults.isNotEmpty)
            Expanded(
              child: ListView.builder(
                itemCount: _studentResults.length,
                itemBuilder: (context, index) {
                  final s = _studentResults[index];
                  return AppCard(
                    margin: const EdgeInsets.only(bottom: 8),
                    onTap: () => _selectStudent(s),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_val(s['student_name']),
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                              if (_has(s['student_code']))
                                Text('Code: ${_val(s['student_code'])}',
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              if (_has(s['student_mobile_no']))
                                Text('Mobile: ${_val(s['student_mobile_no'])}',
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                      ],
                    ),
                  );
                },
              ),
            )
          else if (_selectedStudent != null)
            Expanded(child: _buildSelectedStudentPanel())
          else
            const Expanded(
              child: EmptyState(
                message: 'Search for a student to view their tokens, wallet, and order history',
                icon: Icons.person_search_outlined,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSelectedStudentPanel() {
    final student = _selectedStudent;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(_val(student['student_name']),
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _selectedStudent = null;
                        _selectedStudentBalanceFuture = null;
                      }),
                      child: const Text('Change'),
                    ),
                  ],
                ),
                if (_has(student['student_code']))
                  DetailRow(icon: Icons.badge_outlined, label: 'Code', value: _val(student['student_code'])),
                if (_has(student['student_mobile_no']))
                  DetailRow(
                      icon: Icons.phone_outlined, label: 'Mobile', value: _val(student['student_mobile_no'])),
                if (_has(student['hostel_name']))
                  DetailRow(
                      icon: Icons.apartment_outlined, label: 'Hostel', value: _val(student['hostel_name'])),
                if (_has(student['room_no']))
                  DetailRow(
                      icon: Icons.meeting_room_outlined, label: 'Room', value: _val(student['room_no'])),
              ],
            ),
          ),
          if (_selectedStudentBalanceFuture == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('This student has no linked login (user_id) — balances can\'t be looked up.',
                  style: TextStyle(color: AppColors.textSecondary)),
            )
          else
            FutureBuilder<_StudentBalance>(
              future: _selectedStudentBalanceFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(padding: EdgeInsets.all(24), child: LoadingView());
                } else if (snapshot.hasError) {
                  return ErrorView(message: 'Error: ${snapshot.error}');
                }
                final balance = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _balanceTile(
                            'Meal Tokens',
                            '${balance.tokenBalance}',
                            Icons.confirmation_number_outlined,
                            const [Color(0xFF8B5CF6), Color(0xFF6D3FC4)],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _balanceTile(
                            'Wallet',
                            _price(balance.walletBalance),
                            Icons.account_balance_wallet_outlined,
                            const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _creditWallet,
                              icon: const Icon(Icons.add_card_outlined, size: 18),
                              label: const Text('Credit Wallet'),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.success, foregroundColor: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _bulkCancellingStudentOrders ? null : _bulkCancelStudentOrders,
                              icon: _bulkCancellingStudentOrders
                                  ? const SizedBox(
                                      height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.event_busy_outlined, size: 18, color: AppColors.danger),
                              label: Text(_bulkCancellingStudentOrders ? 'Working...' : 'Mark Absent',
                                  style: const TextStyle(color: AppColors.danger)),
                              style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.danger)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: AppSectionBanner(
                          title: 'Recent Orders', icon: Icons.receipt_long_outlined, margin: EdgeInsets.zero),
                    ),
                    const SizedBox(height: 10),
                    if (balance.recentOrders.isEmpty)
                      const EmptyState(message: 'No orders yet', icon: Icons.restaurant_outlined)
                    else
                      ...balance.recentOrders.map((o) => AppCard(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(_val(o['product_id']),
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                                      Text(_formatDate(o['date']),
                                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                    ],
                                  ),
                                ),
                                if (_has(o['state'])) StatusPill(label: _val(o['state'])),
                              ],
                            ),
                          )),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _balanceTile(String label, String value, IconData icon, List<Color> colors) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.white, size: 20),
          const SizedBox(height: 8),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // MENU MANAGEMENT
  // ---------------------------------------------------------------------

  Future<List<dynamic>> _fetchProducts() async {
    final response = await widget.client.callKw({
      'model': 'lunch.product',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [],
        'fields': ['name', 'category_id', 'price', 'supplier_id', 'description', 'allow_coupon', 'active'],
        'order': 'active desc, category_id, name',
      },
    });
    return response;
  }

  Future<List<dynamic>> _fetchCategories() async {
    final response = await widget.client.callKw({
      'model': 'lunch.product.category',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [],
        'fields': ['id', 'name'],
      },
    });
    return response as List<dynamic>;
  }

  Future<List<dynamic>> _fetchSuppliers() async {
    final response = await widget.client.callKw({
      'model': 'lunch.supplier',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [],
        'fields': ['id', 'name'],
      },
    });
    return response as List<dynamic>;
  }

  void _refreshProducts() {
    setState(() => _productsFuture = _fetchProducts());
  }

  Future<void> _toggleProductActive(dynamic product) async {
    final id = product['id'] as int;
    final newActive = !(product['active'] == true);
    try {
      await widget.client.callKw({
        'model': 'lunch.product',
        'method': 'write',
        'args': [
          [id],
          {'active': newActive}
        ],
        'kwargs': {},
      });
      _refreshProducts();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update product: ${friendlyError(e)}')),
        );
      }
    }
  }

  Future<void> _openProductForm({dynamic product}) async {
    final categories = await _categoriesFuture;
    final suppliers = await _suppliersFuture;
    if (!mounted) return;

    final nameController = TextEditingController(text: product != null ? _val(product['name']) : '');
    final priceController =
        TextEditingController(text: product != null ? (product['price'] ?? '').toString() : '');
    final descriptionController =
        TextEditingController(text: product != null ? _val(product['description']) : '');
    int? categoryId = product != null && product['category_id'] is List && product['category_id'].isNotEmpty
        ? product['category_id'][0] as int
        : (categories.isNotEmpty ? categories[0]['id'] as int : null);
    int? supplierId = product != null && product['supplier_id'] is List && product['supplier_id'].isNotEmpty
        ? product['supplier_id'][0] as int
        : (suppliers.isNotEmpty ? suppliers[0]['id'] as int : null);
    bool allowCoupon = product != null && product['allow_coupon'] == true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text(product == null ? 'Add Menu Item' : 'Edit Menu Item',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameController, decoration: const InputDecoration(labelText: 'Name')),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  value: categoryId,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: categories
                      .map<DropdownMenuItem<int>>(
                          (c) => DropdownMenuItem(value: c['id'] as int, child: Text(_val(c['name']))))
                      .toList(),
                  onChanged: (v) => setDialogState(() => categoryId = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  value: supplierId,
                  decoration: const InputDecoration(labelText: 'Vendor'),
                  items: suppliers
                      .map<DropdownMenuItem<int>>(
                          (s) => DropdownMenuItem(value: s['id'] as int, child: Text(_val(s['name']))))
                      .toList(),
                  onChanged: (v) => setDialogState(() => supplierId = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Price', prefixText: '₹ '),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descriptionController,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description (optional)'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Token Eligible'),
                  value: allowCoupon,
                  onChanged: (v) => setDialogState(() => allowCoupon = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              child: Text(product == null ? 'Add' : 'Save'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;

    final name = nameController.text.trim();
    final price = double.tryParse(priceController.text.trim()) ?? 0;
    if (name.isEmpty || categoryId == null || supplierId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Name, category and vendor are required')));
      }
      return;
    }

    final values = {
      'name': name,
      'category_id': categoryId,
      'supplier_id': supplierId,
      'price': price,
      'description': descriptionController.text.trim(),
      'allow_coupon': allowCoupon,
    };

    try {
      if (product == null) {
        await widget.client.callKw({
          'model': 'lunch.product',
          'method': 'create',
          'args': [values],
          'kwargs': {},
        });
      } else {
        await widget.client.callKw({
          'model': 'lunch.product',
          'method': 'write',
          'args': [
            [product['id']],
            values
          ],
          'kwargs': {},
        });
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(product == null ? 'Menu item added' : 'Menu item updated')));
      }
      _refreshProducts();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save menu item: ${friendlyError(e)}')),
        );
      }
    }
  }

  Widget _buildMenuTab() {
    return FutureBuilder<List<dynamic>>(
      future: _productsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading menu...');
        } else if (snapshot.hasError) {
          return ErrorView(message: 'Error: ${snapshot.error}');
        }
        final products = snapshot.data ?? [];
        return Stack(
          children: [
            if (products.isEmpty)
              const EmptyState(message: 'No menu items yet', icon: Icons.restaurant_menu_outlined)
            else
              ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                itemCount: products.length,
                itemBuilder: (context, index) {
                  final p = products[index];
                  final isActive = p['active'] == true;
                  return AppCard(
                    onTap: () => _openProductForm(product: p),
                    child: Opacity(
                      opacity: isActive ? 1.0 : 0.5,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(_val(p['name']),
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                    ),
                                    Text(_price(p['price']),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    if (_has(p['category_id']))
                                      AppTag(label: _val(p['category_id']), icon: Icons.category_outlined),
                                    if (_has(p['supplier_id']))
                                      AppTag(
                                          label: _val(p['supplier_id']),
                                          icon: Icons.storefront_outlined,
                                          color: AppColors.info),
                                    if (p['allow_coupon'] == true)
                                      const AppTag(
                                          label: 'Token Eligible',
                                          icon: Icons.confirmation_number_outlined,
                                          color: AppColors.success),
                                    if (!isActive)
                                      const AppTag(
                                          label: 'Inactive',
                                          icon: Icons.visibility_off_outlined,
                                          color: AppColors.textSecondary),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: isActive ? 'Deactivate' : 'Activate',
                            icon: Icon(isActive ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                            onPressed: () => _toggleProductActive(p),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.extended(
                onPressed: () => _openProductForm(),
                icon: const Icon(Icons.add),
                label: const Text('Add Item'),
              ),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------
  // REPORTS
  // ---------------------------------------------------------------------

  Future<_ReportData> _fetchReport() async {
    final since = DateFormat('yyyy-MM-dd').format(DateTime.now().subtract(const Duration(days: 6)));

    final byDay = await widget.client.callKw({
      'model': 'lunch.order',
      'method': 'read_group',
      'args': [
        [
          ['date', '>=', since]
        ],
        ['date'],
        ['date:day']
      ],
      'kwargs': {'lazy': false},
    });

    final ordersByDay = <_CategoryCount>[];
    for (final g in (byDay as List)) {
      final label = _val(g['date:day']).isNotEmpty ? _val(g['date:day']) : g['date:day']?.toString() ?? '';
      final count = ((g['__count'] ?? 0) as num).toInt();
      if (label.isNotEmpty) ordersByDay.add(_CategoryCount(label, count));
    }

    final byProduct = await widget.client.callKw({
      'model': 'lunch.order',
      'method': 'read_group',
      'args': [
        [
          ['date', '>=', since]
        ],
        ['product_id'],
        ['product_id']
      ],
      'kwargs': {'lazy': false},
    });
    final topProducts = <_CategoryCount>[];
    for (final g in (byProduct as List)) {
      final label = _val(g['product_id']);
      final count = ((g['__count'] ?? 0) as num).toInt();
      if (label.isNotEmpty) topProducts.add(_CategoryCount(label, count));
    }
    topProducts.sort((a, b) => b.count.compareTo(a.count));

    final totalOrders = await widget.client.callKw({
      'model': 'lunch.order',
      'method': 'search_count',
      'args': [
        [
          ['date', '>=', since]
        ]
      ],
      'kwargs': {},
    });
    final cancelledOrders = await widget.client.callKw({
      'model': 'lunch.order',
      'method': 'search_count',
      'args': [
        [
          ['date', '>=', since],
          ['state', '=', 'cancelled']
        ]
      ],
      'kwargs': {},
    });

    return _ReportData(
      ordersByDay: ordersByDay,
      topProducts: topProducts.take(8).toList(),
      totalOrders: totalOrders as int,
      cancelledOrders: cancelledOrders as int,
    );
  }

  Widget _buildReportsTab() {
    return FutureBuilder<_ReportData>(
      future: _reportFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading reports...');
        } else if (snapshot.hasError) {
          return ErrorView(message: 'Error: ${snapshot.error}');
        }
        final data = snapshot.data!;
        final maxDay =
            data.ordersByDay.isEmpty ? 1 : data.ordersByDay.map((e) => e.count).reduce((a, b) => a > b ? a : b);

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: _balanceTile('Orders (7 days)', '${data.totalOrders}', Icons.receipt_long_outlined,
                      const [Color(0xFF3B82F6), Color(0xFF1D4ED8)]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _balanceTile('Cancelled', '${data.cancelledOrders}', Icons.cancel_outlined,
                      const [Color(0xFFEF4444), Color(0xFFB91C1C)]),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(color: AppColors.primary.withOpacity(0.10), blurRadius: 12, offset: const Offset(0, 6)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Orders Per Day',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 160,
                    child: data.ordersByDay.isEmpty
                        ? const EmptyState(message: 'No orders in the last 7 days', icon: Icons.bar_chart_outlined)
                        : BarChart(
                            BarChartData(
                              maxY: maxDay * 1.25,
                              barTouchData: BarTouchData(enabled: false),
                              gridData: const FlGridData(show: false),
                              borderData: FlBorderData(show: false),
                              titlesData: FlTitlesData(
                                leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 28,
                                    getTitlesWidget: (value, meta) {
                                      final i = value.toInt();
                                      if (i < 0 || i >= data.ordersByDay.length) return const SizedBox.shrink();
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(data.ordersByDay[i].label,
                                            style: const TextStyle(fontSize: 9.5, color: AppColors.textSecondary)),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barGroups: [
                                for (var i = 0; i < data.ordersByDay.length; i++)
                                  BarChartGroupData(x: i, barRods: [
                                    BarChartRodData(
                                      toY: data.ordersByDay[i].count.toDouble(),
                                      color: _paletteColor(i),
                                      width: 18,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ]),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const AppSectionBanner(title: 'Most Ordered (7 days)', icon: Icons.leaderboard_outlined, margin: EdgeInsets.zero),
            const SizedBox(height: 10),
            if (data.topProducts.isEmpty)
              const EmptyState(message: 'No data yet', icon: Icons.leaderboard_outlined)
            else
              ...List.generate(data.topProducts.length, (i) {
                final p = data.topProducts[i];
                final max = data.topProducts.first.count;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(p.label,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                          ),
                          Text('${p.count}',
                              style: TextStyle(fontWeight: FontWeight.w800, color: _paletteColor(i))),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: LinearProgressIndicator(
                          value: max == 0 ? 0 : p.count / max,
                          minHeight: 8,
                          backgroundColor: _paletteColor(i).withOpacity(0.14),
                          valueColor: AlwaysStoppedAnimation<Color>(_paletteColor(i)),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mess Admin'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(text: 'Orders'),
            Tab(text: 'Menu'),
            Tab(text: 'Feedback'),
            Tab(text: 'Dues'),
            Tab(text: 'Students'),
            Tab(text: 'Items'),
            Tab(text: 'Reports'),
          ],
        ),
      ),
      body: AppScreenBackground(
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildTodayOrdersTab(),
            DailyMenuAdmin(client: widget.client),
            MessFeedbackAdmin(client: widget.client),
            MessDuesReport(client: widget.client),
            _buildStudentsTab(),
            _buildMenuTab(),
            _buildReportsTab(),
          ],
        ),
      ),
    );
  }
}
