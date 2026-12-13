import 'dart:async';
import 'package:flutter/material.dart';
import 'package:untitled/main.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// A single RVG core value shown under the logo — label + a brand color
/// (gold, teal and navy, sampled from the Oct-2026 logo artwork).
class _SplashHighlight {
  final String label;
  final Color color;
  const _SplashHighlight(this.label, this.color);
}

/// App launch screen — shows the RVG hexagon logo, then cycles through
/// each of its six colored segments' values one at a time (a highlighted
/// pill in that segment's color, plus a matching dot indicator), before
/// handing off to the existing login screen. Purely presentational — no
/// business logic, session handling stays entirely in [MyHomePage].
class SplashScreen extends StatefulWidget {
  const SplashScreen({Key? key}) : super(key: key);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  // The six core values, in the colors of the logo (gold / teal / navy).
  static const Color _gold = Color(0xFFBF8C3B);
  static const Color _teal = Color(0xFF00838A);
  static const Color _navy = Color(0xFF1F3A5F);

  static const List<_SplashHighlight> _highlights = [
    _SplashHighlight('Holistic Development', _gold),
    _SplashHighlight('Academic Excellence', _teal),
    _SplashHighlight('Financial Support', _navy),
    _SplashHighlight('Strong Alumni', _gold),
    _SplashHighlight('Networking', _teal),
    _SplashHighlight('Values & Ethics', _navy),
  ];

  static const Duration _stepDuration = Duration(milliseconds: 1100);

  late final AnimationController _logoController;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoFade;

  int _activeIndex = 0;
  Timer? _cycleTimer;

  @override
  void initState() {
    super.initState();

    _logoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _logoScale = CurvedAnimation(parent: _logoController, curve: Curves.easeOutBack);
    _logoFade = CurvedAnimation(parent: _logoController, curve: Curves.easeIn);
    _logoController.forward();

    _cycleTimer = Timer.periodic(_stepDuration, (timer) {
      if (!mounted) return;
      setState(() {
        _activeIndex = (_activeIndex + 1) % _highlights.length;
      });
    });

    // One full cycle through every segment, then hand off to the login
    // screen exactly as the app used to start.
    Future.delayed(_stepDuration * (_highlights.length + 1), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const MyHomePage(title: 'Rvg Education Foundation'),
        ),
      );
    });
  }

  @override
  void dispose() {
    _cycleTimer?.cancel();
    _logoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = _highlights[_activeIndex];

    return Scaffold(
      body: AppScreenBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ScaleTransition(
                    scale: _logoScale,
                    child: FadeTransition(
                      opacity: _logoFade,
                      // The full logo already carries the name, so no
                      // separate title is needed under it.
                      child: Image.asset(
                        'assets/rvg_logo_full.png',
                        width: 290,
                      ),
                    ),
                  ),
                  const SizedBox(height: 34),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 350),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.3),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Container(
                      key: ValueKey(current.label),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                      decoration: BoxDecoration(
                        color: current.color.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: current.color.withOpacity(0.45)),
                      ),
                      child: Text(
                        current.label,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: current.color,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(_highlights.length, (i) {
                      final isActive = i == _activeIndex;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: isActive ? 20 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: isActive
                              ? _highlights[i].color
                              : _highlights[i].color.withOpacity(0.3),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
