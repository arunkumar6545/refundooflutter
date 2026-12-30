import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_logo.dart';
import '../../services/auth_service.dart';

/// Launch screen: a short branded moment while the session is restored, then
/// straight to the right place. It never blocks on scanning messages - the
/// dashboard syncs in the background and shows progress there.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  // Shortest time the intro stays up so it never flashes by.
  static const _minShow = Duration(milliseconds: 2000);
  // Google silent sign-in can hang with a bad connection; never wait longer.
  static const _restoreTimeout = Duration(seconds: 6);

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  late final Animation<double> _logoAnim =
      CurvedAnimation(parent: _intro, curve: const Interval(0.0, 0.85));

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.of(context).disableAnimations) {
      _intro.value = 1; // reduced motion: show the final state, no looping
    } else {
      _intro.forward();
      _loop.repeat();
    }
  }

  @override
  void initState() {
    super.initState();
    _route();
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  Future<void> _route() async {
    final prefs = await SharedPreferences.getInstance();
    final wasSignedIn = prefs.getBool('auth_signed_in') ?? false;

    final results = await Future.wait<bool>([
      AuthService()
          .restoreSession()
          .timeout(_restoreTimeout, onTimeout: () => wasSignedIn)
          .catchError((_) => wasSignedIn),
      Future.delayed(_minShow, () => true),
    ]);
    if (!mounted) return;

    if (!results[0]) {
      context.go('/login');
    } else if (!(prefs.getBool('has_completed_setup') ?? false)) {
      context.go('/permissions');
    } else {
      context.go('/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B1730), Color(0xFF0A4B57)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const Spacer(flex: 3),
              SizedBox(
                width: 240,
                height: 240,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Soft expanding rings behind the logo.
                    AnimatedBuilder(
                      animation: _loop,
                      builder: (_, __) => CustomPaint(
                        size: const Size(240, 240),
                        painter: _RingsPainter(_loop.value, _intro.value),
                      ),
                    ),
                    AppLogo(
                      size: 112,
                      borderRadius: 30,
                      showGlow: false, // the rings give depth; a glow looks like a slab on dark
                      animation: _logoAnim,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _Rise(
                controller: _intro,
                from: 0.35,
                child: Text(
                  'Refundoo',
                  style: text.headlineMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _Rise(
                controller: _intro,
                from: 0.5,
                child: Text(
                  'Every refund, tracked.',
                  style: text.bodyMedium?.copyWith(color: Colors.white70),
                ),
              ),
              const Spacer(flex: 3),
              _Rise(
                controller: _intro,
                from: 0.6,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 48),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SizedBox(
                          height: 4,
                          child: AnimatedBuilder(
                            animation: _loop,
                            builder: (_, __) => CustomPaint(
                              size: const Size(double.infinity, 4),
                              painter: _BarPainter(_loop.value),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.lock_outline_rounded,
                              size: 14, color: Colors.white54),
                          const SizedBox(width: 6),
                          Text(
                            'Your messages are read on this device only',
                            style: text.bodySmall?.copyWith(color: Colors.white54),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fades and lifts [child] in, starting at [from] (0..1) of the intro.
class _Rise extends StatelessWidget {
  const _Rise({required this.controller, required this.from, required this.child});

  final AnimationController controller;
  final double from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(
      parent: controller,
      curve: Interval(from, math.min(1.0, from + 0.45), curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: curve,
      builder: (_, c) => Opacity(
        opacity: curve.value,
        child: Transform.translate(offset: Offset(0, (1 - curve.value) * 14), child: c),
      ),
      child: child,
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.t, this.reveal);

  final double t;
  final double reveal;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      final r = 62 + p * 58;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = AppColors.primary.withValues(alpha: (1 - p) * 0.35 * reveal),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.t != t || old.reveal != reveal;
}

/// Indeterminate bar: a short bright segment sliding across a faint track.
class _BarPainter extends CustomPainter {
  _BarPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final track = Paint()..color = Colors.white.withValues(alpha: 0.12);
    canvas.drawRect(Offset.zero & size, track);
    final w = size.width * 0.3;
    final x = (size.width + w) * Curves.easeInOut.transform(t) - w;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, 0, w, size.height), const Radius.circular(4)),
      Paint()..color = AppColors.primary,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.t != t;
}
