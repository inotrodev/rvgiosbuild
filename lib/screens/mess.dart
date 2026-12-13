import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:untitled/screens/daily_menu.dart';
import 'package:untitled/screens/mess_feedback.dart';
import 'package:untitled/services/razorpay_config.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Token + wallet balance, transaction history, and active (unexpired,
/// unused) meal tokens for the logged-in student — everything the
/// "Tokens" tab needs, fetched together so it renders as one unit.
class _WalletData {
  final int tokenBalance;
  final double walletBalance;
  final List<dynamic> cashmoves;
  final List<dynamic> activeCoupons;

  const _WalletData({
    required this.tokenBalance,
    required this.walletBalance,
    required this.cashmoves,
    required this.activeCoupons,
  });
}

/// Mess — user-side lunch/mess management, built on Odoo's Community
/// "Lunch" module plus your custom `lunch_coupon` token/coupon system
/// (`lunch.meal.coupon` / `lunch.monthly.allowance`), confirmed directly
/// against the module source (lunch, lunch_coupon, lunch_qr):
///
/// - A student has a token ("meal coupon") balance — `lunch.meal.coupon`
///   rows in state 'active' (and `is_real_coupon = true`), each a flat
///   1-meal unit (no per-coupon rupee value field), expiring at month
///   end. `lunch.order.get_user_balances()` (an `@api.model` RPC
///   callable with no args, using the calling session's own user)
///   returns `{coupon_balance, wallet_balance}` directly — the
///   authoritative numbers, so this screen no longer sums cashmoves
///   itself for the balance display.
/// - Placing an order only creates the `lunch.order` row; the actual
///   token/wallet deduction happens when `action_order` runs on it
///   server-side (via `LunchOrder._process_payment`), which the
///   previous version of this screen never called — orders sat in
///   'new' with no payment ever processed. Fixed here.
/// - Cancelling should call `action_cancel` (state -> 'cancelled'),
///   not `unlink` — the base module defines `action_cancel` for this
///   exact purpose, and hard-deleting an order that already consumed a
///   token leaves that coupon's `order_id` dangling.
/// - `lunch.product.allow_coupon` marks which menu items can be paid
///   with a token; others are always charged to the wallet balance.
///
/// Scope (per your instructions): user-side only — browse today's menu,
/// place/cancel an order, view order history, and view (read-only) token
/// + wallet balance. Payment gateway integration and in-app wallet
/// top-up are deliberately left out — top-up/allowance is handled
/// manually on the Odoo side for now.
class MessScreen extends StatefulWidget {
  final OdooClient client;

  const MessScreen({Key? key, required this.client}) : super(key: key);

  @override
  _MessScreenState createState() => _MessScreenState();
}

class _MessScreenState extends State<MessScreen> {
  late Future<List<dynamic>> _menuFuture;
  late Future<List<dynamic>> _ordersFuture;
  late Future<_WalletData> _walletFuture;
  final Set<int> _orderingProductIds = {};
  String? _skippingMeal;
  bool _bulkSkipping = false;

  /// Marks a skipped meal's `lunch.order` record so it's distinguishable
  /// from an admin/no-show cancellation in reporting.
  static const String _skipNote = 'Skipped by student';
  final Set<int> _cancellingOrderIds = {};

  /// Cached from the last wallet fetch, purely so the order-confirm
  /// dialog can say whether an order will likely use a token — the
  /// server (`_process_payment`) is the actual source of truth and
  /// re-checks this itself when the order is placed.
  int _lastKnownTokenBalance = 0;

  late final Razorpay _razorpay;
  bool _isToppingUp = false;

  /// The amount requested for the top-up currently in flight — Razorpay's
  /// client-side success callback doesn't reliably echo back the custom
  /// `notes` set on checkout, so the amount to credit is tracked here
  /// instead of trusted from the callback payload.
  double? _pendingTopUpAmount;

  @override
  void initState() {
    super.initState();
    _menuFuture = _fetchMenu();
    _ordersFuture = _fetchOrders();
    _walletFuture = _fetchWallet();

    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _onPaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _onPaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _onExternalWallet);
  }

  @override
  void dispose() {
    _razorpay.clear();
    super.dispose();
  }

  void _refreshAll() {
    setState(() {
      _menuFuture = _fetchMenu();
      _ordersFuture = _fetchOrders();
      _walletFuture = _fetchWallet();
    });
  }

  Future<List<dynamic>> _fetchMenu() async {
    final response = await widget.client.callKw({
      'model': 'lunch.product',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['active', '=', true],
        ],
        'fields': ['name', 'category_id', 'price', 'supplier_id', 'description', 'allow_coupon'],
        'order': 'category_id, name',
      },
    });
    return response;
  }

  /// Only today's orders — "My Orders" is a same-day view (matching the
  /// same-day nature of lunch/dinner ordering itself), not an order
  /// history log.
  Future<List<dynamic>> _fetchOrders() async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return [];

    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final response = await widget.client.callKw({
      'model': 'lunch.order',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['user_id', '=', userId],
          ['date', '=', today],
        ],
        'fields': [
          'product_id',
          'category_id',
          'date',
          'price',
          'state',
          'note',
          'coupon_used_amount',
          'wallet_used_amount',
        ],
        'order': 'id desc',
        'limit': 200,
      },
    });
    return response;
  }

  Future<_WalletData> _fetchWallet() async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return const _WalletData(tokenBalance: 0, walletBalance: 0, cashmoves: [], activeCoupons: []);

    // The authoritative balances — no in-Dart summing needed, this is
    // the exact same calculation the Odoo backend itself uses.
    final balances = await widget.client.callKw({
      'model': 'lunch.order',
      'method': 'get_user_balances',
      'args': [],
      'kwargs': {},
    });

    final cashmoves = await widget.client.callKw({
      'model': 'lunch.cashmove',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['user_id', '=', userId],
        ],
        'fields': ['amount', 'description', 'date'],
        'order': 'date desc, id desc',
        'limit': 200,
      },
    });

    final activeCoupons = await widget.client.callKw({
      'model': 'lunch.meal.coupon',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['user_id', '=', userId],
          ['state', '=', 'active'],
          ['is_real_coupon', '=', true],
        ],
        'fields': ['name', 'expire_date'],
        'order': 'expire_date asc',
        'limit': 50,
      },
    });

    final tokenBalance = ((balances['coupon_balance'] ?? 0) as num).toInt();
    final walletBalance = ((balances['wallet_balance'] ?? 0) as num).toDouble();
    if (mounted) _lastKnownTokenBalance = tokenBalance;

    return _WalletData(
      tokenBalance: tokenBalance,
      walletBalance: walletBalance,
      cashmoves: cashmoves,
      activeCoupons: activeCoupons,
    );
  }

  /// Prompts for an amount, then opens Razorpay Checkout for it. The
  /// wallet itself is only credited from [_onPaymentSuccess], once
  /// Razorpay reports the payment went through.
  Future<void> _addMoney() async {
    if (RazorpayConfig.keyId == 'YOUR_RAZORPAY_KEY_ID') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Razorpay Key ID not configured yet — set it in razorpay_config.dart'),
        ),
      );
      return;
    }

    final amountController = TextEditingController();
    final amount = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Add Money to Wallet', style: TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: amountController,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Amount',
            prefixText: '₹ ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = double.tryParse(amountController.text.trim());
              if (value == null || value <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter a valid amount')),
                );
                return;
              }
              Navigator.of(context).pop(value);
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (amount == null) return;

    final userRows = await widget.client.callKw({
      'model': 'res.users',
      'method': 'read',
      'args': [
        [widget.client.sessionId?.userId]
      ],
      'kwargs': {
        'fields': ['name', 'email', 'phone']
      },
    });
    final user = userRows.isNotEmpty ? userRows[0] : {};

    final options = {
      'key': RazorpayConfig.keyId,
      'amount': (amount * 100).round(), // Razorpay expects the smallest currency unit (paise).
      'name': RazorpayConfig.companyName,
      'description': RazorpayConfig.description,
      'prefill': {
        'name': (user['name'] ?? '').toString(),
        'contact': (user['phone'] ?? '').toString(),
        'email': (user['email'] ?? '').toString(),
      },
      'notes': {'amount_rupees': amount.toString()},
    };

    setState(() {
      _isToppingUp = true;
      _pendingTopUpAmount = amount;
    });
    try {
      _razorpay.open(options);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isToppingUp = false;
          _pendingTopUpAmount = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open payment: ${friendlyError(e)}')),
        );
      }
    }
  }

  /// The amount actually charged isn't reliably returned in Razorpay's
  /// client-side success response — the custom `notes` set on checkout
  /// aren't guaranteed to be echoed back in `response.data`. Uses the
  /// amount recorded in [_addMoney] just before opening checkout
  /// instead, since Razorpay doesn't let the amount change mid-flow.
  Future<void> _onPaymentSuccess(PaymentSuccessResponse response) async {
    final userId = widget.client.sessionId?.userId;
    final amount = _pendingTopUpAmount;
    _pendingTopUpAmount = null;
    if (userId == null || amount == null || amount <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Payment succeeded (ID ${response.paymentId}) but the amount could not be confirmed — contact the mess office to credit your wallet manually.'),
          ),
        );
        setState(() => _isToppingUp = false);
      }
      return;
    }

    try {
      await widget.client.callKw({
        'model': 'lunch.cashmove',
        'method': 'create',
        'args': [
          {
            'user_id': userId,
            'amount': amount,
            'description': 'Wallet top-up via Razorpay (${response.paymentId})',
          }
        ],
        'kwargs': {},
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment successful — wallet credited')),
        );
      }
      _refreshAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Payment went through but crediting the wallet failed: ${friendlyError(e)}. Contact the mess office with payment ID ${response.paymentId}.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isToppingUp = false);
    }
  }

  void _onPaymentError(PaymentFailureResponse response) {
    _pendingTopUpAmount = null;
    if (!mounted) return;
    setState(() => _isToppingUp = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Payment failed: ${response.message ?? 'Unknown error'}')),
    );
  }

  void _onExternalWallet(ExternalWalletResponse response) {
    if (!mounted) return;
    setState(() => _isToppingUp = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Payment continued via ${response.walletName ?? 'external wallet'}')),
    );
  }

  /// LUNCH can only be ordered before 6:00 AM and DINNER only before
  /// 3:00 PM. Enforced client-side rather than via the server's own
  /// `check_order_time` since that method isn't safely callable over
  /// RPC — it expects a `lunch.product` recordset, not a plain id.
  /// Returns null when ordering is open, or a message to show when it
  /// isn't.
  String? _orderCutoffMessage(dynamic product) {
    final name = _toString(product['name']).toUpperCase();
    final now = TimeOfDay.now();
    final minutes = now.hour * 60 + now.minute;
    if (name == 'LUNCH' && minutes >= 6 * 60) {
      return 'LUNCH orders are only accepted before 6:00 AM.';
    }
    if (name == 'DINNER' && minutes >= 15 * 60) {
      return 'DINNER orders are only accepted before 3:00 PM.';
    }
    return null;
  }

  Future<void> _placeOrder(dynamic product) async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return;

    final cutoffMessage = _orderCutoffMessage(product);
    if (cutoffMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(cutoffMessage)));
      return;
    }

    final productId = product['id'] as int;
    final allowsCoupon = product['allow_coupon'] == true;
    final willUseToken = allowsCoupon && _lastKnownTokenBalance > 0;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Confirm Order', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          'Order "${_toString(product['name'])}" for today?\n\n'
          '${willUseToken ? 'This will use 1 of your meal tokens.' : allowsCoupon ? 'You have no tokens left — this will be charged to your wallet.' : 'This item will be charged to your wallet.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Order'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _orderingProductIds.add(productId));
    try {
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final orderId = await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'create',
        'args': [
          {
            'product_id': productId,
            'user_id': userId,
            'date': today,
            'note': '',
          }
        ],
        'kwargs': {},
      });

      // Creating the order alone doesn't charge anything — the actual
      // token/wallet deduction (LunchOrder._process_payment) only runs
      // inside action_order, so it has to be called explicitly here.
      await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'action_order',
        'args': [
          [orderId]
        ],
        'kwargs': {},
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Order placed')),
        );
      }
      _refreshAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not place order: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _orderingProductIds.remove(productId));
      }
    }
  }

  Future<void> _cancelOrder(dynamic order) async {
    final orderId = order['id'] as int;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Cancel Order', style: TextStyle(fontWeight: FontWeight.w800)),
        content: const Text('Cancel this order?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep Order'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Cancel Order'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _cancellingOrderIds.add(orderId));
    try {
      // action_cancel (state -> 'cancelled'), not unlink — hard-deleting
      // an order that already consumed a token would leave that
      // lunch.meal.coupon's order_id pointing at a record that no
      // longer exists.
      await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'action_cancel',
        'args': [
          [orderId]
        ],
        'kwargs': {},
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Order cancelled')),
        );
      }
      _refreshAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not cancel order: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _cancellingOrderIds.remove(orderId));
      }
    }
  }

  String _toString(dynamic value) {
    if (value == null || value == false) return '';
    if (value is List && value.length > 1) return value[1].toString();
    return value.toString();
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

  String _price(dynamic value) {
    double amount = 0;
    if (value is num) amount = value.toDouble();
    return '₹${amount.toStringAsFixed(2)}';
  }

  /// Cancellable any time before the kitchen has actually delivered it —
  /// 'new', 'ordered', and 'accepted' are all still safe to cancel
  /// (action_cancel on the server refunds any token/wallet amount
  /// already taken); only 'confirmed' (delivered) is final. DINNER
  /// orders additionally stop being cancellable once it's 3:00 PM or
  /// later (kitchen prep for dinner has already started by then), even
  /// if the order's own state would otherwise still allow it.
  bool _isCancellable(dynamic order) {
    final state = order['state'] as String?;
    final stateAllows = state == 'new' || state == 'ordered' || state == 'accepted';
    if (!stateAllows) return false;

    final mealName = _toString(order['product_id']).toUpperCase();
    if (mealName == 'DINNER') {
      final now = TimeOfDay.now();
      if (now.hour * 60 + now.minute >= 15 * 60) return false;
    }
    return true;
  }

  /// Records that the student is deliberately not eating a meal today,
  /// without placing an order for it — creates a genuine `lunch.order`
  /// row (so there's an auditable record) immediately in state
  /// 'cancelled' (via `action_cancel`, same as any other cancellation,
  /// though there's nothing to refund since it was never charged), with
  /// [_skipNote] in the note field so it reads as a deliberate skip
  /// rather than an admin/no-show cancellation in reporting. Cancelled
  /// orders are already excluded from Mess Admin's "Taking Lunch/Dinner"
  /// headcount, so this immediately keeps the student out of the count.
  Future<void> _skipMeal(String mealName, dynamic product) async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('Skip $mealName Today?', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
            'This lets the mess know you won\'t be eating $mealName today, so they don\'t count you in. '
            'You can still order $mealName normally instead, before the cutoff.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
            child: const Text('Skip Meal'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _skippingMeal = mealName);
    try {
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final orderId = await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'create',
        'args': [
          {
            'product_id': product['id'],
            'user_id': userId,
            'date': today,
            'note': _skipNote,
          }
        ],
        'kwargs': {},
      });
      await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'action_cancel',
        'args': [
          [orderId]
        ],
        'kwargs': {},
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$mealName marked as skipped')),
        );
      }
      _refreshAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not record skip: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _skippingMeal = null);
    }
  }

  /// One button per meal (LUNCH/DINNER) to declare "not eating today"
  /// ahead of time — each reflects whichever of already-ordered,
  /// already-skipped, past-cutoff, or open-to-skip currently applies.
  Widget _buildSkipMealCard(List<dynamic> products, List<dynamic> todaysOrders) {
    Widget mealButton(String meal, int cutoffHour) {
      dynamic product;
      for (final p in products) {
        if (_toString(p['name']).toUpperCase() == meal) {
          product = p;
          break;
        }
      }

      final mealOrders =
          todaysOrders.where((o) => _toString(o['product_id']).toUpperCase() == meal).toList();
      final hasActiveOrder = mealOrders.any((o) => o['state'] != 'cancelled');
      final hasSkipped =
          mealOrders.any((o) => o['state'] == 'cancelled' && _toString(o['note']) == _skipNote);
      final now = TimeOfDay.now();
      final pastCutoff = (now.hour * 60 + now.minute) >= cutoffHour * 60;
      final isSkipping = _skippingMeal == meal;

      String label;
      IconData icon;
      VoidCallback? onTap;
      if (hasSkipped) {
        label = '$meal Skipped';
        icon = Icons.check_circle_outline;
      } else if (hasActiveOrder) {
        label = '$meal Ordered';
        icon = Icons.check_circle_outline;
      } else if (pastCutoff || product == null) {
        label = '$meal Window Closed';
        icon = Icons.lock_clock_outlined;
      } else {
        label = 'Skip $meal';
        icon = Icons.event_busy_outlined;
        onTap = isSkipping ? null : () => _skipMeal(meal, product);
      }

      return Expanded(
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: isSkipping
              ? const SizedBox(height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(icon, size: 15),
          label: Text(isSkipping ? 'Skipping...' : label,
              style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Not eating today?',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          const SizedBox(height: 2),
          const Text('Let the mess know so they don\'t count you in.',
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
          const SizedBox(height: 10),
          Row(
            children: [
              mealButton('LUNCH', 6),
              const SizedBox(width: 10),
              mealButton('DINNER', 15),
            ],
          ),
          const SizedBox(height: 6),
          const Text('Going home for several days? Use the Cancel Order button above.',
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  /// Same "fill in every day with a cancelled record" logic as Mess
  /// Admin's "Mark Absent", but scoped to the logged-in student's own
  /// orders (no student picker needed) and filterable to just LUNCH,
  /// just DINNER, or both — e.g. going home for a week and wanting to
  /// pre-clear dinners only, since lunch is covered elsewhere.
  Future<void> _bulkSkipMeals(List<dynamic> products) async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return;

    dynamic lunchProduct;
    dynamic dinnerProduct;
    for (final p in products) {
      final n = _toString(p['name']).toUpperCase();
      if (n == 'LUNCH') lunchProduct ??= p;
      if (n == 'DINNER') dinnerProduct ??= p;
    }

    String mealFilter = 'BOTH';
    DateTime? fromDate;
    DateTime? toDate;
    final selection = await showDialog<List<dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickFrom() async {
            final picked = await showDatePicker(
              context: context,
              initialDate: fromDate ?? DateTime.now(),
              firstDate: DateTime.now(),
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
            title: const Text('Cancel Orders', style: TextStyle(fontWeight: FontWeight.w800)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Marks you as not eating for every day in the range below, so the mess '
                    'doesn\'t count you in.'),
                const SizedBox(height: 12),
                const Text('Meals', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Both'),
                      selected: mealFilter == 'BOTH',
                      onSelected: (_) => setDialogState(() => mealFilter = 'BOTH'),
                    ),
                    ChoiceChip(
                      label: const Text('Lunch Only'),
                      selected: mealFilter == 'LUNCH',
                      onSelected: (_) => setDialogState(() => mealFilter = 'LUNCH'),
                    ),
                    ChoiceChip(
                      label: const Text('Dinner Only'),
                      selected: mealFilter == 'DINNER',
                      onSelected: (_) => setDialogState(() => mealFilter = 'DINNER'),
                    ),
                  ],
                ),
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
                    ? () => Navigator.of(context).pop([mealFilter, fromDate!, toDate!])
                    : null,
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                child: const Text('Continue'),
              ),
            ],
          );
        },
      ),
    );
    if (selection == null) return;

    final mealFilter2 = selection[0] as String;
    final fromDateOnly = selection[1] as DateTime;
    final toDateOnly = selection[2] as DateTime;
    final wantsLunch = mealFilter2 == 'BOTH' || mealFilter2 == 'LUNCH';
    final wantsDinner = mealFilter2 == 'BOTH' || mealFilter2 == 'DINNER';

    if ((wantsLunch && lunchProduct == null) || (wantsDinner && dinnerProduct == null)) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Menu item not found for the selected meal(s)')));
      }
      return;
    }

    final fromStr = DateFormat('yyyy-MM-dd').format(fromDateOnly);
    final toStr = DateFormat('yyyy-MM-dd').format(toDateOnly);

    setState(() => _bulkSkipping = true);
    try {
      final existing = await widget.client.callKw({
        'model': 'lunch.order',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['user_id', '=', userId],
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
        final dateStr = _toString(o['date']);
        final mealName = _toString(o['product_id']).toUpperCase();
        if (dateStr.isEmpty || mealName.isEmpty) continue;
        covered.add('$dateStr|$mealName');
        if (o['state'] != 'cancelled' && o['state'] != 'confirmed') {
          toCancelIds.add(o['id'] as int);
        }
      }

      final createPayloads = <Map<String, dynamic>>[];
      for (var d = fromDateOnly; !d.isAfter(toDateOnly); d = d.add(const Duration(days: 1))) {
        final dateStr = DateFormat('yyyy-MM-dd').format(d);
        if (wantsLunch && !covered.contains('$dateStr|LUNCH')) {
          createPayloads.add({
            'product_id': lunchProduct['id'],
            'user_id': userId,
            'date': dateStr,
            'note': _skipNote,
          });
        }
        if (wantsDinner && !covered.contains('$dateStr|DINNER')) {
          createPayloads.add({
            'product_id': dinnerProduct['id'],
            'user_id': userId,
            'date': dateStr,
            'note': _skipNote,
          });
        }
      }

      // Only touch orders for the meal(s) actually selected — leave the
      // other meal's existing orders alone when filtered to one meal.
      final relevantCancelIds = wantsLunch && wantsDinner
          ? toCancelIds
          : toCancelIds.where((id) {
              final order = existing.firstWhere((o) => o['id'] == id, orElse: () => null);
              if (order == null) return false;
              final mealName = _toString(order['product_id']).toUpperCase();
              return (wantsLunch && mealName == 'LUNCH') || (wantsDinner && mealName == 'DINNER');
            }).toList();

      if (relevantCancelIds.isEmpty && createPayloads.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Every day in this range is already covered')));
        }
        return;
      }

      final allIds = List<int>.from(relevantCancelIds);
      if (createPayloads.isNotEmpty) {
        final newIds = await widget.client.callKw({
          'model': 'lunch.order',
          'method': 'create',
          'args': [createPayloads],
          'kwargs': {},
        });
        if (newIds is List) {
          allIds.addAll(newIds.map((id) => id as int));
        } else if (newIds is int) {
          allIds.add(newIds);
        }
      }

      if (allIds.isNotEmpty) {
        await widget.client.callKw({
          'model': 'lunch.order',
          'method': 'action_cancel',
          'args': [allIds],
          'kwargs': {},
        });
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Done — $fromStr to $toStr marked as skipped')),
        );
      }
      _refreshAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not complete: ${friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _bulkSkipping = false);
    }
  }

  Widget _buildMenuTab() {
    return FutureBuilder<List<dynamic>>(
      future: _menuFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading today\'s menu...');
        } else if (snapshot.hasError) {
          return ErrorView(message: 'Error: ${snapshot.error}');
        }
        final products = snapshot.data ?? [];
        if (products.isEmpty) {
          return ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 24),
            children: [
              DailyMenuCard(client: widget.client),
              const SizedBox(height: 24),
              const EmptyState(
                message: 'No orderable items available right now',
                icon: Icons.restaurant_outlined,
              ),
            ],
          );
        }

        // Group products by category for a tidier menu.
        final Map<String, List<dynamic>> grouped = {};
        for (final p in products) {
          final cat = _toString(p['category_id']);
          final key = cat.isEmpty ? 'Menu' : cat;
          grouped.putIfAbsent(key, () => []).add(p);
        }

        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 24),
          children: [
            DailyMenuCard(client: widget.client),
            ...grouped.entries.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSectionBanner(title: entry.key, icon: Icons.restaurant_menu_outlined),
                  ...entry.value.map((product) {
                    final productId = product['id'] as int;
                    final isOrdering = _orderingProductIds.contains(productId);
                    return AppCard(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withOpacity(0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.lunch_dining_outlined,
                                color: AppColors.primary, size: 22),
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
                                        _toString(product['name']),
                                        style: const TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      _price(product['price']),
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.primaryDark,
                                      ),
                                    ),
                                  ],
                                ),
                                if (_toString(product['description']).isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    _toString(product['description']),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                                if (_toString(product['supplier_id']).isNotEmpty ||
                                    product['allow_coupon'] == true) ...[
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (_toString(product['supplier_id']).isNotEmpty)
                                        AppTag(
                                          label: _toString(product['supplier_id']),
                                          icon: Icons.storefront_outlined,
                                          color: AppColors.info,
                                        ),
                                      if (product['allow_coupon'] == true)
                                        const AppTag(
                                          label: 'Token Eligible',
                                          icon: Icons.confirmation_number_outlined,
                                          color: AppColors.success,
                                        ),
                                    ],
                                  ),
                                ],
                                Builder(builder: (context) {
                                  final closedMessage = _orderCutoffMessage(product);
                                  final isClosed = closedMessage != null;
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (isClosed) ...[
                                        const SizedBox(height: 4),
                                        Text(closedMessage,
                                            style: const TextStyle(
                                                fontSize: 11.5, color: AppColors.danger, fontWeight: FontWeight.w600)),
                                      ],
                                      const SizedBox(height: 8),
                                      ElevatedButton.icon(
                                        onPressed: (isOrdering || isClosed)
                                            ? null
                                            : () => _placeOrder(product),
                                        icon: isOrdering
                                            ? const SizedBox(
                                                height: 14,
                                                width: 14,
                                                child: CircularProgressIndicator(
                                                    strokeWidth: 2, color: Colors.white),
                                              )
                                            : Icon(
                                                isClosed
                                                    ? Icons.lock_clock_outlined
                                                    : Icons.add_shopping_cart_outlined,
                                                size: 16),
                                        label: Text(isOrdering
                                            ? 'Ordering...'
                                            : isClosed
                                                ? 'Closed'
                                                : 'Order'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.primary,
                                          foregroundColor: Colors.white,
                                        ),
                                      ),
                                    ],
                                  );
                                }),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            );
          }),
          ],
        );
      },
    );
  }

  /// Top of My Orders: the Cancel Order button (opens the date-range
  /// cancel dialog, which also covers a single day) and the quick
  /// "not eating today" card.
  Widget _buildCancelHeader(List<dynamic> orders) {
    return FutureBuilder<List<dynamic>>(
      future: _menuFuture,
      builder: (context, productsSnapshot) {
        final products = productsSnapshot.data ?? [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _bulkSkipping || products.isEmpty
                      ? null
                      : () => _bulkSkipMeals(products),
                  icon: _bulkSkipping
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.event_busy_outlined, size: 18),
                  label: Text(_bulkSkipping ? 'Working...' : 'Cancel Order'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ),
            _buildSkipMealCard(products, orders),
          ],
        );
      },
    );
  }

  Widget _buildOrdersTab() {
    return FutureBuilder<List<dynamic>>(
      future: _ordersFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading your orders...');
        } else if (snapshot.hasError) {
          return ErrorView(message: 'Error: ${snapshot.error}');
        }
        final orders = snapshot.data ?? [];
        return ListView.builder(
          padding: const EdgeInsets.only(top: 8, bottom: 24),
          // Index 0 is the Cancel Order header; an empty-state row follows
          // it when there are no orders yet.
          itemCount: orders.isEmpty ? 2 : orders.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) return _buildCancelHeader(orders);
            if (orders.isEmpty) {
              return const Padding(
                padding: EdgeInsets.only(top: 24),
                child: EmptyState(
                  message: 'No meal orders placed today yet',
                  icon: Icons.receipt_long_outlined,
                ),
              );
            }
            final order = orders[index - 1];
            final orderId = order['id'] as int;
            final state = order['state'] as String?;
            final isCancelling = _cancellingOrderIds.contains(orderId);
            return AppCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EventDateBadge(date: _parse(order['date']), color: AppColors.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _toString(order['product_id']),
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            if ((state ?? '').isNotEmpty) StatusPill(label: state!),
                          ],
                        ),
                        const SizedBox(height: 6),
                        DetailRow(
                          icon: Icons.calendar_today_outlined,
                          label: 'Date',
                          value: _formatDate(order['date']),
                        ),
                        Builder(builder: (context) {
                          final couponAmt = (order['coupon_used_amount'] as num?)?.toDouble() ?? 0;
                          final walletAmt = (order['wallet_used_amount'] as num?)?.toDouble() ?? 0;
                          if (couponAmt <= 0 && walletAmt <= 0) {
                            return DetailRow(
                              icon: Icons.payments_outlined,
                              label: 'Price',
                              value: _price(order['price']),
                            );
                          }
                          return DetailRow(
                            icon: Icons.confirmation_number_outlined,
                            label: 'Paid With',
                            value: couponAmt > 0
                                ? 'Meal Token${walletAmt > 0 ? ' + ${_price(walletAmt)} Wallet' : ''}'
                                : '${_price(walletAmt)} Wallet',
                          );
                        }),
                        if (_toString(order['note']).isNotEmpty)
                          DetailRow(
                            icon: Icons.notes_outlined,
                            label: 'Note',
                            value: _toString(order['note']),
                          ),
                        if (_isCancellable(order)) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton.icon(
                              onPressed:
                                  isCancelling ? null : () => _cancelOrder(order),
                              icon: isCancelling
                                  ? const SizedBox(
                                      height: 14,
                                      width: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.close, size: 16, color: AppColors.danger),
                              label: Text(
                                isCancelling ? 'Cancelling...' : 'Cancel Order',
                                style: const TextStyle(color: AppColors.danger),
                              ),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: AppColors.danger),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTokensTab() {
    return FutureBuilder<_WalletData>(
      future: _walletFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading your tokens...');
        } else if (snapshot.hasError) {
          return ErrorView(message: 'Error: ${snapshot.error}');
        }
        final data = snapshot.data ??
            const _WalletData(tokenBalance: 0, walletBalance: 0, cashmoves: [], activeCoupons: []);
        final coupons = data.activeCoupons;

        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: AppColors.headerGradient,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    const Icon(Icons.confirmation_number_outlined, color: Colors.white, size: 22),
                    const SizedBox(height: 6),
                    const Text(
                      'Meal Tokens',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${data.tokenBalance}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      data.tokenBalance == 0
                          ? 'No tokens left — token-eligible orders will use your wallet instead'
                          : 'Each token-eligible order uses 1 token automatically',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Meal token allowance is set up by the mess office',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AppSectionBanner(
                title: coupons.isEmpty ? 'Active Tokens' : 'Active Tokens (${coupons.length})',
                icon: Icons.confirmation_number_outlined,
                margin: EdgeInsets.zero,
              ),
            ),
            const SizedBox(height: 10),
            if (coupons.isEmpty)
              const EmptyState(
                message: 'No active meal tokens right now',
                icon: Icons.confirmation_number_outlined,
              )
            else
              ...coupons.map((c) {
                final expiry = _parse(c['expire_date']);
                return AppCard(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.success.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.confirmation_number_outlined,
                            color: AppColors.success, size: 18),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _toString(c['name']).isEmpty ? 'Meal Token' : _toString(c['name']),
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                            ),
                            if (expiry != null) ...[
                              const SizedBox(height: 2),
                              Text('Expires ${_formatDate(c['expire_date'])}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            ],
                          ],
                        ),
                      ),
                      const AppTag(
                        label: '1 Meal',
                        icon: Icons.check_circle_outline,
                        color: AppColors.success,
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

  Widget _buildWalletTab() {
    return FutureBuilder<_WalletData>(
      future: _walletFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView(label: 'Loading your wallet...');
        } else if (snapshot.hasError) {
          return ErrorView(message: 'Error: ${snapshot.error}');
        }
        final data = snapshot.data ??
            const _WalletData(tokenBalance: 0, walletBalance: 0, cashmoves: [], activeCoupons: []);
        final moves = data.cashmoves;

        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: AppColors.headerGradient,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    const Icon(Icons.account_balance_wallet_outlined, color: Colors.white, size: 22),
                    const SizedBox(height: 6),
                    const Text(
                      'Wallet Balance',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _price(data.walletBalance),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isToppingUp ? null : _addMoney,
                        icon: _isToppingUp
                            ? const SizedBox(
                                height: 14,
                                width: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryDark),
                              )
                            : const Icon(Icons.add_card_outlined, size: 16),
                        label: Text(_isToppingUp ? 'Opening payment...' : 'Add Money'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: AppColors.primaryDark,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Non-token items are always charged to your wallet',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: AppSectionBanner(
                title: 'Transaction History',
                icon: Icons.receipt_long_outlined,
                margin: EdgeInsets.zero,
              ),
            ),
            const SizedBox(height: 10),
            if (moves.isEmpty)
              const EmptyState(
                message: 'No wallet transactions yet',
                icon: Icons.account_balance_wallet_outlined,
              )
            else
              ...moves.map((m) {
                final amt = m['amount'];
                final amount = amt is num ? amt.toDouble() : 0.0;
                final isCredit = amount >= 0;
                return AppCard(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (isCredit ? AppColors.success : AppColors.danger)
                              .withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isCredit
                              ? Icons.arrow_downward_outlined
                              : Icons.arrow_upward_outlined,
                          color: isCredit ? AppColors.success : AppColors.danger,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _toString(m['description']).isEmpty
                                  ? (isCredit ? 'Wallet Top-up' : 'Meal Deduction')
                                  : _toString(m['description']),
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _formatDate(m['date']),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${isCredit ? '+' : ''}${_price(amount)}',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: isCredit ? AppColors.success : AppColors.danger,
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
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Mess'),
          bottom: const TabBar(
            isScrollable: true,
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'My Orders'),
              Tab(text: 'Menu'),
              Tab(text: 'Feedback'),
              Tab(text: 'Tokens'),
              Tab(text: 'Wallet'),
            ],
          ),
        ),
        body: AppScreenBackground(
          child: TabBarView(
            children: [
              _buildOrdersTab(),
              _buildMenuTab(),
              MessFeedbackStudent(client: widget.client),
              _buildTokensTab(),
              _buildWalletTab(),
            ],
          ),
        ),
      ),
    );
  }
}
