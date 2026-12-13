import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// Management "Profile" — the logged-in management user's own account
/// details. (The student My Profile screen reads an admission application,
/// which management accounts don't have, so this reads `res.users`.)
class ManagementProfileScreen extends StatefulWidget {
  final OdooClient client;

  const ManagementProfileScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<ManagementProfileScreen> createState() => _ManagementProfileScreenState();
}

class _ManagementProfileScreenState extends State<ManagementProfileScreen> {
  late Future<Map<String, dynamic>?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Map<String, dynamic>?> _load() async {
    final userId = widget.client.sessionId?.userId;
    if (userId == null) return null;

    final rows = await widget.client.callKw({
      'model': 'res.users',
      'method': 'read',
      'args': [
        [userId]
      ],
      'kwargs': {
        'fields': ['name', 'login', 'email', 'phone', 'mobile', 'company_id', 'tz', 'image_128'],
      },
    });
    if ((rows as List).isEmpty) return null;
    final user = Map<String, dynamic>.from(rows[0] as Map);

    // Optional: the same person's student/staff record, when they have one.
    try {
      final email = odooText(user['login']).isNotEmpty ? odooText(user['login']) : odooText(user['email']);
      if (email.isNotEmpty) {
        final students = await widget.client.callKw({
          'model': 'student.student',
          'method': 'search_read',
          'args': [],
          'kwargs': {
            'domain': [
              ['student_application_email_id', '=ilike', email]
            ],
            'fields': ['student_code', 'hostel_name', 'is_hostel_rector'],
            'limit': 1,
          },
        });
        if ((students as List).isNotEmpty) {
          user['student_code'] = students[0]['student_code'];
          user['hostel_name'] = students[0]['hostel_name'];
          user['is_hostel_rector'] = students[0]['is_hostel_rector'];
        }
      }
    } catch (_) {
      // Extra detail only — the account profile itself still shows.
    }
    return user;
  }

  ImageProvider? _avatar(dynamic raw) {
    if (raw == null || raw == false) return null;
    try {
      return MemoryImage(base64Decode(raw.toString()));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: AppScreenBackground(
        child: FutureBuilder<Map<String, dynamic>?>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${friendlyError(snapshot.error)}');
            }
            final u = snapshot.data;
            if (u == null) {
              return const EmptyState(
                  message: 'Profile not available', icon: Icons.person_off_outlined);
            }

            final avatar = _avatar(u['image_128']);
            final name = odooText(u['name'], fallback: 'Management');

            return ListView(
              padding: const EdgeInsets.fromLTRB(0, 16, 0, 24),
              children: [
                Center(
                  child: CircleAvatar(
                    radius: 44,
                    backgroundColor: AppColors.surfaceMuted,
                    backgroundImage: avatar,
                    child: avatar == null
                        ? Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                            style: const TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primaryDark))
                        : null,
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Text(name,
                      style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary)),
                ),
                const SizedBox(height: 6),
                if (u['is_hostel_rector'] == true)
                  const Center(child: StatusPill(label: 'Hostel Admin', color: AppColors.primary)),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    children: [
                      DetailRow(
                          icon: Icons.account_circle_outlined,
                          label: 'Login',
                          value: odooText(u['login'])),
                      DetailRow(
                          icon: Icons.email_outlined, label: 'Email', value: odooText(u['email'])),
                      DetailRow(
                          icon: Icons.phone_outlined, label: 'Phone', value: odooText(u['phone'])),
                      DetailRow(
                          icon: Icons.smartphone_outlined,
                          label: 'Mobile',
                          value: odooText(u['mobile'])),
                      if (odooHas(u['student_code']))
                        DetailRow(
                            icon: Icons.badge_outlined,
                            label: 'Code',
                            value: odooText(u['student_code'])),
                      if (odooHas(u['hostel_name']))
                        DetailRow(
                            icon: Icons.apartment_outlined,
                            label: 'Hostel',
                            value: odooText(u['hostel_name'])),
                      DetailRow(
                          icon: Icons.business_outlined,
                          label: 'Company',
                          value: odooText(u['company_id'])),
                      DetailRow(
                          icon: Icons.public_outlined,
                          label: 'Time Zone',
                          value: odooText(u['tz'])),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
