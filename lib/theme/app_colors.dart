import 'package:flutter/material.dart';

/// Brand palette for the RVG Hostel app, taken from the RVG hexagon logo:
/// teal, navy and bronze-gold on warm off-white, with clear status colors.
class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF00727A);
  static const Color primaryDark = Color(0xFF0C464F);
  static const Color primaryLight = Color(0xFF4FA8AD);

  static const Color navy = Color(0xFF1B2A41);

  static const Color background = Color(0xFFF7F5F1);
  static const Color surface = Colors.white;
  static const Color surfaceMuted = Color(0xFFF3EEE6);

  static const Color textPrimary = Color(0xFF1B2A41);
  static const Color textSecondary = Color(0xFF5F6B7A);
  static const Color textOnPrimary = Colors.white;

  static const Color success = Color(0xFF2FB170);
  static const Color successLight = Color(0xFFE3F7EC);
  static const Color danger = Color(0xFFE0503E);
  static const Color dangerLight = Color(0xFFFCEAE7);
  static const Color warning = Color(0xFFF5A623);
  static const Color warningLight = Color(0xFFFCF1DD);
  static const Color info = Color(0xFF00727A);
  static const Color infoLight = Color(0xFFE0F0F0);

  static const Color divider = Color(0xFFE7DFD3);

  /// Warm premium accent — used sparingly for badges/highlights that should
  /// pop against the primarily blue palette (e.g. "Admin" pills).
  static const Color accentGold = Color(0xFFC99454);

  static const LinearGradient headerGradient = LinearGradient(
    colors: [Color(0xFF25405F), Color(0xFF03727A)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Deep navy, so admin-only sections read as a different "mode" from the
  /// teal student-facing screens.
  static const LinearGradient adminGradient = LinearGradient(
    colors: [Color(0xFF2B4465), Color(0xFF152238)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient screenGradient = LinearGradient(
    colors: [Color(0xFFF4EFE7), Color(0xFFFFFFFF)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  /// Status label -> color, matching how the deck colors
  /// Pending / Approved / Rejected / Closed style chips.
  ///
  /// Checked in priority order so overlapping substrings (e.g. "not_paid"
  /// containing "paid") resolve to the right bucket.
  static Color statusColor(String? status) {
    final s = (status ?? '').toLowerCase();

    // Invoice / payment states (account.move: invoice_payment_state).
    if (s.contains('not_paid') || s.contains('not paid') || s.contains('unpaid')) {
      return danger;
    }
    if (s.contains('partial')) {
      return warning;
    }
    if (s.contains('reversed')) {
      return danger;
    }
    if (s.contains('in_payment') || s.contains('paid')) {
      return success;
    }

    if (s.contains('approve') || s.contains('closed') || s.contains('done') ||
        s.contains('complete') || s.contains('attend')) {
      return success;
    }
    if (s.contains('reject') || s.contains('deny') || s.contains('cancel') ||
        s.contains('not attend')) {
      return danger;
    }
    if (s.contains('pending') || s.contains('open') || s.contains('progress') ||
        s.contains('wait')) {
      return warning;
    }
    return info;
  }
}
