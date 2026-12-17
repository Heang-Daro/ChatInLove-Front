import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../util/WelcomeBackground.dart';

class AnimatedSplashScreen extends StatefulWidget {
  const AnimatedSplashScreen({super.key});

  @override
  State<AnimatedSplashScreen> createState() => _AnimatedSplashScreenState();
}

class _AnimatedSplashScreenState extends State<AnimatedSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _pulseController;
  late final AnimationController _ambientController;

  late final Animation<double> _logoScale;
  late final Animation<double> _logoOpacity;
  late final Animation<double> _textOpacity;
  late final Animation<Offset> _textSlide;

  @override
  void initState() {
    super.initState();

    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..forward();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6000),
    )..repeat();

    _logoScale = Tween<double>(begin: 0.72, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.0, 0.72, curve: Curves.easeOutBack),
      ),
    );
    _logoOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
      ),
    );
    _textOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.32, 0.9, curve: Curves.easeOut),
      ),
    );
    _textSlide = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.32, 0.95, curve: Curves.easeOutCubic),
      ),
    );
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _pulseController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: welcomeSystemOverlayStyle(context),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        extendBody: true,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [
                    Color(0xFF1A0B14),
                    Color(0xFF28121E),
                    Color(0xFF140A12),
                  ]
                : const [
                    Color(0xFFFFF4F8),
                    Color(0xFFFFE6F0),
                    Color(0xFFFFD8E7),
                  ],
          ),
        ),
        child: Stack(
          children: [
            // Soft ambient glow orbs + floating hearts
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _ambientController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _AmbientLovePainter(
                      progress: _ambientController.value,
                      isDark: isDark,
                    ),
                  );
                },
              ),
            ),

            // Main center logo + animated aura + title
            SafeArea(
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Spacer(flex: 3),

                    // Animated Logo with pulsing ripple rings
                    FadeTransition(
                      opacity: _logoOpacity,
                      child: ScaleTransition(
                        scale: _logoScale,
                        child: AnimatedBuilder(
                          animation: _pulseController,
                          builder: (context, child) {
                            final t = _pulseController.value;
                            final ring1 = t;
                            final ring2 = (t + 0.5) % 1.0;
                            final breathe =
                                1.0 + math.sin(t * math.pi * 2) * 0.025;

                            return SizedBox(
                              width: 196,
                              height: 196,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  _buildRippleRing(ring1, isDark),
                                  _buildRippleRing(ring2, isDark),
                                  Transform.scale(
                                    scale: breathe,
                                    child: child,
                                  ),
                                ],
                              ),
                            );
                          },
                          child: Container(
                            width: 112,
                            height: 112,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.pinkAccent.withValues(
                                    alpha: isDark ? 0.42 : 0.28,
                                  ),
                                  blurRadius: 28,
                                  spreadRadius: 4,
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: Image.asset(
                                'assets/icon/app_icon.png',
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => Container(
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      colors: [
                                        Color(0xFFFF4081),
                                        Color(0xFFFF7A6E),
                                      ],
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.favorite_rounded,
                                    color: Colors.white,
                                    size: 54,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 18),

                    // Brand Name & Tagline
                    FadeTransition(
                      opacity: _textOpacity,
                      child: SlideTransition(
                        position: _textSlide,
                        child: Column(
                          children: [
                            ShaderMask(
                              shaderCallback: (bounds) => const LinearGradient(
                                colors: [
                                  Color(0xFFFF3D85),
                                  Color(0xFFFF7E6B),
                                ],
                              ).createShader(bounds),
                              child: const Text(
                                'In Love',
                                style: TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Closer every moment',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.4,
                                color: isDark
                                    ? Colors.pink.shade100.withValues(
                                        alpha: 0.72,
                                      )
                                    : Colors.pink.shade700.withValues(
                                        alpha: 0.72,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const Spacer(flex: 3),

                    // Smooth pulsing 3-dot loader
                    FadeTransition(
                      opacity: _textOpacity,
                      child: AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, _) {
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(3, (i) {
                              final phase =
                                  (_pulseController.value + i * 0.22) % 1.0;
                              final wave = 0.5 +
                                  0.5 * math.sin(phase * math.pi * 2);
                              return Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                width: 7 + wave * 3,
                                height: 7 + wave * 3,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.pinkAccent.withValues(
                                    alpha: 0.35 + wave * 0.65,
                                  ),
                                ),
                              );
                            }),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 36),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildRippleRing(double t, bool isDark) {
    final size = 112 + t * 84;
    final opacity = (1.0 - t).clamp(0.0, 1.0) * (isDark ? 0.32 : 0.28);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.pinkAccent.withValues(alpha: opacity),
          width: 2.0,
        ),
      ),
    );
  }
}

class _AmbientLovePainter extends CustomPainter {
  final double progress;
  final bool isDark;

  const _AmbientLovePainter({required this.progress, required this.isDark});

  static const List<({double x, double y, double size, double speed})> _hearts =
      [
        (x: 0.14, y: 0.22, size: 12, speed: 1.0),
        (x: 0.82, y: 0.18, size: 15, speed: 0.85),
        (x: 0.25, y: 0.68, size: 10, speed: 1.15),
        (x: 0.78, y: 0.74, size: 14, speed: 0.95),
        (x: 0.50, y: 0.14, size: 9, speed: 1.25),
        (x: 0.12, y: 0.48, size: 11, speed: 0.9),
        (x: 0.88, y: 0.46, size: 10, speed: 1.1),
      ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // Top-right and bottom-left subtle glow orbs
    final orbPaint1 = Paint()
      ..color = Colors.pinkAccent.withValues(alpha: isDark ? 0.10 : 0.12)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 70);
    canvas.drawCircle(
      Offset(size.width * 0.85, size.height * 0.16),
      110,
      orbPaint1,
    );

    final orbPaint2 = Paint()
      ..color = const Color(0xFFFF8A65).withValues(alpha: isDark ? 0.08 : 0.10)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 80);
    canvas.drawCircle(
      Offset(size.width * 0.15, size.height * 0.82),
      125,
      orbPaint2,
    );

    // Floating hearts gently bobbing
    for (int i = 0; i < _hearts.length; i++) {
      final h = _hearts[i];
      final phase = (progress * h.speed + i * 0.17) % 1.0;
      final driftY = math.sin(phase * math.pi * 2) * 14;
      final driftX = math.cos(phase * math.pi * 2) * 6;
      final alpha = (0.08 + 0.08 * math.sin(phase * math.pi * 2)).clamp(
        0.04,
        0.18,
      );
      final paint = Paint()
        ..color = (isDark ? Colors.pink.shade200 : Colors.pinkAccent)
            .withValues(alpha: alpha);

      _drawHeart(
        canvas,
        Offset(size.width * h.x + driftX, size.height * h.y + driftY),
        h.size,
        paint,
      );
    }
  }

  void _drawHeart(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path()
      ..moveTo(c.dx, c.dy + r * 0.45)
      ..cubicTo(
        c.dx - r * 1.2,
        c.dy - r * 0.25,
        c.dx - r * 0.55,
        c.dy - r * 1.15,
        c.dx,
        c.dy - r * 0.45,
      )
      ..cubicTo(
        c.dx + r * 0.55,
        c.dy - r * 1.15,
        c.dx + r * 1.2,
        c.dy - r * 0.25,
        c.dx,
        c.dy + r * 0.45,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _AmbientLovePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}
