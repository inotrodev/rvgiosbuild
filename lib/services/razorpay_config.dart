/// Razorpay configuration for the "Add Money to Wallet" feature.
///
/// SECURITY: only the Key ID goes here — it's the *publishable* half of
/// a Razorpay key pair and is safe to ship inside an app (Razorpay's own
/// Checkout SDK is designed to be initialized with it client-side).
///
/// The Key **Secret** must NEVER be placed in this app, in any file, or
/// anywhere else in the client. It's only used to create orders and
/// verify payment signatures — a job for a trusted server, not a
/// distributed mobile app. This integration is deliberately client-only
/// (per explicit instruction), which means payments are NOT
/// cryptographically verified before the wallet is credited — the app
/// trusts Razorpay's own client-side success callback. Anyone who can
/// reach the Odoo RPC endpoint directly could, in principle, credit a
/// wallet without an accompanying real payment. If that risk ever
/// becomes a problem, the fix is a small server-side Odoo endpoint that
/// creates the Razorpay order and verifies the payment signature with
/// the secret key before crediting — happy to draft that later.
class RazorpayConfig {
  RazorpayConfig._();

  /// Live Key ID from Razorpay Dashboard -> Settings -> API Keys. This
  /// is a LIVE key — real payments happen once this is wired in.
  static const String keyId = 'rzp_live_TXbzMn9AHdOngG';

  /// Shown in the Razorpay checkout sheet.
  static const String companyName = 'RVG Educational Foundation';
  static const String description = 'Mess Wallet Top-up';
}
