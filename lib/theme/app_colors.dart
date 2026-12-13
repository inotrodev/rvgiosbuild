import 'package:flutter/material.dart';

/// Brand palette for the RVG Hostel app, inspired by the FretBox
/// "Community Digital Assistant" look: bright sky blue, deep navy
/// accents, soft light-blue surfaces and clear status colors.
class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF1E9FE0);
  static const Color primaryDark = Color(0xFF0E6FA8);
  static const Color primaryLight = Color(0xFF6FC6EF);

  static const Color navy = Color(0xFF14304D);

  static const Color background = Color(0xFFF3F9FD);
  static const Color surface = Colors.white;
  static const Color surfaceMuted = Color(0xFFEAF6FD);

  static const Color textPrimary = Color(0xFF16324F);
  static const Color textSecondary = Color(0xFF5D7893);
  static const Color textOnPrimary = Colors.white;

  static const Color success = Color(0xFF2FB170);
  static const Color successLight = Color(0xFFE3F7EC);
  static const Color danger = Color(0xFFE0503E);
  static const Color dangerLight = Color(0xFFFCEAE7);
  static const Color warning = Color(0xFFF5A623);
  static const Color warningLight = Color(0xFFFCF1DD);
  static const Color info = Color(0xFF1E9FE0);
  static const Color infoLight = Color(0xFFE3F3FC);

  static const Color divider = Color(0xFFDCEBF5);

  /// Warm premium accent — used sparingly for badges/highlights that should
  /// pop against the primarily blue palette (e.g. "Admin" pills).
  static const Color accentGold = Color(0xFFF6B93B);

  static const LinearGradient headerGradient = LinearGradient(
    colors: [Color(0xFF35B4EA), Color(0xFF1D7FC4)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Deep indigo/violet — deliberately distinct from the student-facing
  /// blue theme so admin-only sections read as a different "mode" at a
  /// glance.
  static const LinearGradient adminGradient = LinearGradient(
    colors: [Color(0xFF6C3EC9), Color(0xFF34206B)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient screenGradient = LinearGradient(
    colors: [Color(0xFFEAF6FD), Color(0xFFFFFFFF)],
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
