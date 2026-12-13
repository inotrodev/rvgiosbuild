import 'package:flutter/material.dart';
import 'package:untitled/services/emergency_call.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Management "Emergency Contact Numbers" — the three emergency lines, each
/// tappable to open the dialer pre-filled (it never auto-dials).
class ManagementEmergencyScreen extends StatelessWidget {
  const ManagementEmergencyScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Emergency Contacts')),
      body: AppScreenBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
          children: [
            const AppSectionBanner(
              title: 'Emergency Contact Numbers',
              icon: Icons.emergency_outlined,
            ),
            for (var i = 0; i < managementEmergencyNumbers.length; i++)
              AppCard(
                onTap: () => dialNumber(context, managementEmergencyNumbers[i]),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.phone_in_talk_outlined,
                          color: AppColors.danger, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Emergency Contact ${i + 1}',
                              style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary)),
                          const SizedBox(height: 2),
                          Text(managementEmergencyNumbers[i],
                              style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                  letterSpacing: 0.5)),
                        ],
                      ),
                    ),
                    const Icon(Icons.call, color: AppColors.success),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
