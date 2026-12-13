import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../theme/app_colors.dart';

/// Shortens a caught error/exception for display in a SnackBar or similar
/// tight space, so a verbose Odoo exception (which often includes a full
/// server traceback) can't overflow the widget it's shown in. Full text is
/// preserved by [ErrorView], which is scrollable and offers "Show full
/// error" + "Copy error" instead of truncating.
String friendlyError(dynamic error, {int maxLength = 180}) {
  final text = error.toString();
  if (text.length <= maxLength) return text;
  return '${text.substring(0, maxLength)}...';
}

/// Shared, reusable UI building blocks used across the RVG app so every
/// screen shares one consistent, FretBox-inspired look: bold blue section
/// banners, soft rounded cards, and clear status pills.

/// A bold blue banner used as a section title, matching the deck's
/// "Mission" / "Analytics" / "Complaint Management" style headers.
class AppSectionBanner extends StatelessWidget {
  final String title;
  final IconData? icon;
  final EdgeInsetsGeometry margin;

  const AppSectionBanner({
    Key? key,
    required this.title,
    this.icon,
    this.margin = const EdgeInsets.fromLTRB(16, 16, 16, 12),
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A rounded white surface with a soft shadow, the base building block for
/// list rows and detail sections across the app.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  const AppCard({
    Key? key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.10),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );

    if (onTap == null) {
      return Padding(padding: margin, child: content);
    }

    return Padding(
      padding: margin,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: content,
        ),
      ),
    );
  }
}

/// A small colored status pill, e.g. Pending / Approved / Rejected.
class StatusPill extends StatelessWidget {
  final String label;
  final Color? color;

  const StatusPill({Key? key, required this.label, this.color})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final Color c = color ?? AppColors.statusColor(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: c.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withOpacity(0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: c,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// A styled Approve / Reject (or Attend / Not-Attend) button pair, matching
/// the deck's consent / leave-approval flows.
class ApproveRejectRow extends StatelessWidget {
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final String approveLabel;
  final String rejectLabel;

  const ApproveRejectRow({
    Key? key,
    this.onApprove,
    this.onReject,
    this.approveLabel = 'Approve',
    this.rejectLabel = 'Reject',
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            onPressed: onApprove,
            icon: const Icon(Icons.check_circle, size: 18),
            label: Text(approveLabel),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: onReject,
            icon: const Icon(Icons.cancel, size: 18),
            label: Text(rejectLabel),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

/// Label / value row used inside detail cards.
class DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;

  const DetailRow({
    Key? key,
    required this.label,
    required this.value,
    this.icon,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: AppColors.primary),
            const SizedBox(width: 10),
          ],
          SizedBox(
            width: 128,
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-bleed soft blue-to-white gradient background used behind screen
/// bodies, matching the deck's light blue page backgrounds. Also carries
/// the [InotroBrandFooter] watermark, so every screen built on top of
/// this background shows the brand consistently without each screen
/// having to add it itself.
class AppScreenBackground extends StatelessWidget {
  final Widget child;
  final bool showBrandFooter;

  const AppScreenBackground({
    Key? key,
    required this.child,
    this.showBrandFooter = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: AppColors.screenGradient),
      child: showBrandFooter
          ? Column(
              children: [
                Expanded(child: child),
                const InotroBrandFooter(dense: true),
              ],
            )
          : child,
    );
  }
}

/// Small "Inotro [icon] AIOS" brand watermark — a pill with clear space
/// between the two brand words and a small icon acting as the divider
/// mark between them. Shown at the bottom of the login screen and, via
/// [AppScreenBackground], every other screen in the app.
class InotroBrandFooter extends StatelessWidget {
  final bool dense;
  final Color? textColor;
  final Color? accentColor;

  const InotroBrandFooter({
    Key? key,
    this.dense = false,
    this.textColor,
    this.accentColor,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final text = textColor ?? AppColors.textSecondary;
    final accent = accentColor ?? AppColors.primary;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: dense ? 6 : 0),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 14, vertical: dense ? 5 : 6),
          decoration: BoxDecoration(
            color: text.withOpacity(0.07),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'INOTRO',
                style: TextStyle(
                  fontSize: dense ? 9.5 : 11,
                  fontWeight: FontWeight.w800,
                  color: text,
                  letterSpacing: 1.1,
                ),
              ),
              SizedBox(width: dense ? 6 : 8),
              Icon(Icons.auto_awesome, size: dense ? 9 : 11, color: accent.withOpacity(0.75)),
              SizedBox(width: dense ? 6 : 8),
              Text(
                'AIOS',
                style: TextStyle(
                  fontSize: dense ? 9.5 : 11,
                  fontWeight: FontWeight.w800,
                  color: text,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  final String? label;
  const LoadingView({Key? key, this.label}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: AppColors.primary),
          if (label != null) ...[
            const SizedBox(height: 12),
            Text(label!, style: const TextStyle(color: AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}

/// Shows an error message inside a scrollable area so a long Odoo
/// exception (which often includes a full server traceback) can never
/// overflow the screen. Long messages are collapsed to a preview by
/// default, with "Show full error" to expand and "Copy error" to copy the
/// complete text — handy for reporting the exact error back.
class ErrorView extends StatefulWidget {
  final String message;
  const ErrorView({Key? key, required this.message}) : super(key: key);

  @override
  State<ErrorView> createState() => _ErrorViewState();
}

class _ErrorViewState extends State<ErrorView> {
  static const int _previewLength = 240;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final isLong = widget.message.length > _previewLength;
    final displayText = (!isLong || _expanded)
        ? widget.message
        : '${widget.message.substring(0, _previewLength)}...';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AppColors.danger, size: 40),
            const SizedBox(height: 10),
            Text(
              displayText,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            if (isLong)
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded ? 'Show less' : 'Show full error'),
              ),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: widget.message));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Error copied to clipboard')),
                );
              },
              icon: const Icon(Icons.copy_outlined, size: 16),
              label: const Text('Copy error'),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final String message;
  final IconData icon;

  const EmptyState({
    Key? key,
    required this.message,
    this.icon = Icons.inbox_outlined,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.primaryLight, size: 48),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A compact "tear-off calendar" style date badge — abbreviated month on
/// top, big day number below — colored to match a status/bucket. Used to
/// give list rows (events, registrations, ...) a quick visual date anchor.
class EventDateBadge extends StatelessWidget {
  final DateTime? date;
  final Color color;

  const EventDateBadge({Key? key, required this.date, required this.color})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final month = date != null ? DateFormat('MMM').format(date!).toUpperCase() : '--';
    final day = date != null ? DateFormat('d').format(date!) : '--';
    return Container(
      width: 54,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            month,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            day,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// A small rounded tag/chip for short categorical text (event category,
/// type, etc.) shown inline with an optional icon. Renders nothing for an
/// empty label so callers can use it unconditionally.
class AppTag extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color color;

  const AppTag({
    Key? key,
    required this.label,
    this.icon,
    this.color = AppColors.primary,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      margin: const EdgeInsets.only(right: 6, bottom: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// A selectable filter chip — used to build a status/category filter row
/// above a list (e.g. "All / Open / Closed") when the set of categories is
/// only known at runtime (from the data itself), so a fixed TabBar can't
/// be used. Filled + colored when selected, outlined-and-muted otherwise.
class AppFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  const AppFilterChip({
    Key? key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color = AppColors.primary,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? color : color.withOpacity(0.10),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: color.withOpacity(selected ? 0 : 0.35)),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A rainbow-sparkle "success" celebration — a spinning rainbow ring
/// behind a scaling check mark, with sparkles bursting outward, auto-
/// dismissing itself after ~1.9s. Show with
/// `showDialog(context: context, barrierDismissible: false, builder: (_)
/// => CelebrationDialog(title: '...', message: '...'))` and await it so
/// the caller can navigate away right after it closes.
class CelebrationDialog extends StatefulWidget {
  final String title;
  final String message;

  const CelebrationDialog({Key? key, required this.title, required this.message}) : super(key: key);

  @override
  State<CelebrationDialog> createState() => _CelebrationDialogState();
}

class _CelebrationDialogState extends State<CelebrationDialog> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const List<Color> _rainbow = [
    Color(0xFFEF4444),
    Color(0xFFF59E0B),
    Color(0xFFFACC15),
    Color(0xFF22C55E),
    Color(0xFF3B82F6),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))
      ..addListener(() => setState(() {}))
      ..forward();
    Future.delayed(const Duration(milliseconds: 1900), () {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _sparkle(int i) {
    const count = 8;
    final angle = (i / count) * 2 * math.pi;
    final delayStart = 0.08 * (i % 4);
    final t = ((_controller.value - delayStart) / (1 - delayStart)).clamp(0.0, 1.0);
    final opacity = (t < 0.5 ? t * 2 : (1 - t) * 2).clamp(0.0, 1.0);
    final radius = 58 + 22 * t;
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(math.cos(angle) * radius, math.sin(angle) * radius),
        child: Icon(Icons.auto_awesome, size: 16, color: _rainbow[i % _rainbow.length]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _controller.value.clamp(0.0, 1.0);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 30, offset: Offset(0, 14))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 160,
              height: 160,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform.rotate(
                    angle: t * 2 * math.pi,
                    child: Container(
                      width: 130,
                      height: 130,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: SweepGradient(colors: _rainbow),
                      ),
                    ),
                  ),
                  Container(
                    width: 102,
                    height: 102,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                  ),
                  Transform.scale(
                    scale: Curves.elasticOut.transform(t),
                    child: const Icon(Icons.check_circle, color: AppColors.success, size: 72),
                  ),
                  for (var i = 0; i < 8; i++) _sparkle(i),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(widget.title,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            Text(widget.message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
