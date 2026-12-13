import 'dart:async';

import 'package:flutter/material.dart';
import 'package:untitled/services/app_config.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'home_page.dart'; // Import the HomePage widget
import 'screens/interviewer_dashboard.dart';
import 'services/notice_notification_service.dart';
import 'services/role_helper.dart';
import 'session_helper.dart'; // Update the import path if necessary
import 'splash_screen.dart';
import 'theme/app_theme.dart';
import 'theme/app_colors.dart';
import 'widgets/app_widgets.dart';
// Import the login screen

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RVG Hostel',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      initialRoute: '/splash',
      routes: {
        '/splash': (context) => const SplashScreen(),
        '/': (context) => const MyHomePage(title: 'Rvg Education Foundation'),
        '/home': (context) => HomePage(client: OdooClient(AppConfig.baseUrl)), // Example route for HomePage
      },
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  // Same violet family used across the dashboard/interview flow, so the
  // login screen reads as part of the same themed app rather than the
  // older plain-blue look.
  static const Color _brandPurple = Color(0xFF8B5CF6);
  static const Color _brandPurpleDark = Color(0xFF6D3FC4);

  bool _isLoading = false; // To show loading indicator
  bool _obscurePassword = true;

  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  /// A pure interviewer (interviewer group, not also admin/approver)
  /// lands directly on the Interviewer Dashboard instead of the general
  /// home page — everyone else's landing screen is unchanged.
  Future<Widget> _landingScreenFor(OdooClient client, int? userId) async {
    if (userId != null && await RoleHelper.isPureInterviewer(client, userId)) {
      return InterviewerDashboardScreen(client: client);
    }
    return HomePage(client: client);
  }

  Future<void> _checkSession() async {
    final prevSession = await SessionHelper.restoreSession();
    if (prevSession != null) {
      // Session exists, navigate to the right landing screen
      final client = OdooClient(AppConfig.baseUrl, prevSession);
      unawaited(NoticeNotificationService.saveSession(prevSession.id));
      unawaited(NoticeNotificationService.checkNow());
      final landing = await _landingScreenFor(client, prevSession.userId);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => landing,
        ),
      );
    }
  }

  Future<void> _authenticateUser(String username, String password) async {
    setState(() {
      _isLoading = true;
    });

    final client = OdooClient(AppConfig.baseUrl);

    try {
      final session = await client.authenticate('RVG1', username, password);

      // Fetch the student_id using the userId from the session
      final userId = session.userId;
      final studentResponse = await client.callKw({
        'model': 'student.student',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [['user_id', '=', userId]],
          'fields': ['id'],
          'limit': 1,
        },
      });

      final studentId = studentResponse.isNotEmpty ? studentResponse[0]['id'] : null;

      if (studentId != null) {
        // Store the studentId in the session
        await SessionHelper.storeStudentId(studentId);
      }

      await SessionHelper.storeSession(session, userId);
      unawaited(NoticeNotificationService.saveSession(session.id));
      unawaited(NoticeNotificationService.checkNow());

      final landing = await _landingScreenFor(client, userId);

      setState(() {
        _isLoading = false; // Stop loading
      });
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => landing,
        ),
      );
    } on OdooException catch (e) {
      setState(() {
        _isLoading = false; // Stop loading
      });
      _showErrorDialog('Authentication Error', 'Invalid username or password');
    } catch (e) {
      setState(() {
        _isLoading = false; // Stop loading
      });
      _showErrorDialog('Unexpected Error', 'An unexpected error occurred: $e');
    }
  }

  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          content: Text(message),
          actions: <Widget>[
            TextButton(
              child: const Text('OK'),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  /// The brand mark + "Welcome back" form card — the entire login UI on
  /// a narrow (mobile) screen, and the right-hand pane on a wide
  /// (desktop/web) screen where [_LoginBrandPanel] fills the left side.
  /// Scales its own sizing to the available width via [LayoutBuilder]
  /// rather than fixed pixel values, so it stays proportioned on
  /// anything from a small phone to a large desktop window.
  Widget _buildLoginFormColumn({required bool showLogoHeader}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final compact = w < 360;
        final markSize = w.clamp(280, 480) * 0.20;
        final formMaxWidth = w < 460 ? w : 420.0;

        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 24, vertical: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (showLogoHeader) ...[
                _brandMark(size: markSize, onDark: false),
                const SizedBox(height: 20),
                Text(
                  'RVG Educational Foundation',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: compact ? 20 : 24,
                    fontWeight: FontWeight.w800,
                    color: _brandPurpleDark,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Hostel Management',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 28),
              ],
              Container(
            width: double.infinity,
            constraints: BoxConstraints(maxWidth: formMaxWidth),
            padding: EdgeInsets.all(compact ? 18 : 24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: _brandPurple.withOpacity(0.16),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Welcome back',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Sign in to continue',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _usernameController,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _passwordController,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(_obscurePassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                    ),
                  ),
                  obscureText: _obscurePassword,
                ),
                const SizedBox(height: 22),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _brandPurple,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _isLoading
                        ? null
                        : () {
                            _authenticateUser(
                              _usernameController.text,
                              _passwordController.text,
                            );
                          },
                    child: _isLoading
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Login'),
                  ),
                ),
                ],
                  ),
                ),
                const SizedBox(height: 28),
                const InotroBrandFooter(),
              ],
            ),
        );
      },
    );
  }



  Widget _brandMark({required double size, required bool onDark}) =>
      _BrandMark(size: size, onDark: onDark);

  /// A soft violet-tinted background for the form side of the login
  /// screen — deliberately not the shared [AppScreenBackground] (which
  /// is blue-tinted and used everywhere else in the app), so this one
  /// screen reads in the same violet theme as the logo/brand panel next
  /// to it.
  Widget _formBackground({required Widget child}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFF3EEFF), Color(0xFFFFFFFF)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          // Wide (desktop/web) screens get a two-pane "professional
          // login window": institutional branding on the left, the form
          // on the right — otherwise the form card floats alone in a
          // sea of empty background. Narrow screens keep the original
          // single-column mobile layout.
          final isWide = constraints.maxWidth > 900;
          if (isWide) {
            return Row(
              children: [
                const Expanded(flex: 5, child: _LoginBrandPanel()),
                Expanded(
                  flex: 4,
                  child: _formBackground(
                    child: Center(child: _buildLoginFormColumn(showLogoHeader: false)),
                  ),
                ),
              ],
            );
          }
          return _formBackground(
            child: SafeArea(
              child: Center(child: _buildLoginFormColumn(showLogoHeader: true)),
            ),
          );
        },
      ),
    );
  }
}

/// Colourful violet/purple hero panel for the login screen — a flat
/// vector brand mark and foundation name only, deliberately without any
/// photos or logo image, for a clean, professional first impression.
/// Sizes itself
/// relative to the panel's own width via [LayoutBuilder] so it stays
/// proportioned from a small split-screen window up to a large monitor.
class _LoginBrandPanel extends StatelessWidget {
  const _LoginBrandPanel();

  Widget _blob(double size, double opacity) => Container(
        width: size,
        height: size,
        decoration:
            BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(opacity)),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF6D3FC4), Color(0xFF8B5CF6), Color(0xFFEC4899)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(right: -60, top: -60, child: _blob(220, 0.10)),
          Positioned(left: -50, bottom: 80, child: _blob(180, 0.08)),
          Positioned(right: 40, bottom: -70, child: _blob(150, 0.09)),
          Center(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final markSize = constraints.maxHeight.clamp(300, 900) * 0.14;
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _BrandMark(size: markSize, onDark: true),
                      const SizedBox(height: 28),
                      const Text(
                        'RVG Educational Foundation',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Hostel Management System',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.4),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The real RVG logo on a clean circular frame — sized relative to the
/// available space via [LayoutBuilder] callers, so it scales crisply
/// from a small phone up to a large desktop window. Falls back to a
/// flat "RVG" monogram if the image asset can't load, so the brand mark
/// never breaks even in that edge case.
class _BrandMark extends StatelessWidget {
  final double size;
  final bool onDark;

  const _BrandMark({required this.size, required this.onDark});

  static const Color _brandPurple = Color(0xFF8B5CF6);
  static const Color _brandPurpleDark = Color(0xFF6D3FC4);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.16),
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: (onDark ? Colors.black : _brandPurple).withOpacity(0.20),
            blurRadius: size * 0.22,
            offset: Offset(0, size * 0.09),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Image.asset(
        'assets/logo.png',
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Text(
          'RVG',
          style: TextStyle(
            fontSize: size * 0.30,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.5,
            color: onDark ? _brandPurpleDark : Colors.white,
          ),
        ),
      ),
    );
  }
}

