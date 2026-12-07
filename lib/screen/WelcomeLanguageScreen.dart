import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../provider/LanguageProvider.dart';
import '../util/LanguagePicker.dart';

class WelcomeLanguageScreen extends StatefulWidget {
  final VoidCallback onNext;

  const WelcomeLanguageScreen({
    super.key,
    required this.onNext,
  });

  @override
  State<WelcomeLanguageScreen> createState() => _WelcomeLanguageScreenState();
}

class _WelcomeLanguageScreenState extends State<WelcomeLanguageScreen>
    with TickerProviderStateMixin {
  late final AnimationController _bgController;
  late final AnimationController _pulseController;
  late final AnimationController _entranceController;

  late final Animation<double> _fadeIn;
  late final Animation<Offset> _slideUp;

  static final List<_HeartParticle> _particles = List.generate(18, (i) {
    final rng = math.Random(42 + i * 17);
    return _HeartParticle(
      xFraction: rng.nextDouble(),
      startPhase: rng.nextDouble(),
      speed: 0.55 + rng.nextDouble() * 0.75,
      size: 12 + rng.nextDouble() * 20,
      swayAmplitude: 12 + rng.nextDouble() * 26,
      swayFrequency: 1.0 + rng.nextDouble() * 1.4,
      maxOpacity: 0.10 + rng.nextDouble() * 0.16,
      filled: i % 3 != 0,
      tilt: (rng.nextDouble() - 0.5) * 0.5,
    );
  });

  @override
  void initState() {
    super.initState();
    _bgController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();

    _fadeIn = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOutCubic,
    );
    _slideUp = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(_fadeIn);
  }

  @override
  void dispose() {
    _bgController.dispose();
    _pulseController.dispose();
    _entranceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    final current = lang.currentLanguage;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Soft ambient breathing gradient orbs + floating hearts
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _bgController,
              builder: (context, _) {
                final t = _bgController.value;
                return CustomPaint(
                  painter: _FloatingHeartsPainter(
                    progress: t,
                    particles: _particles,
                    isDark: isDark,
                  ),
                );
              },
            ),
          ),

          // Foreground content
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: FadeTransition(
                    opacity: _fadeIn,
                    child: SlideTransition(
                      position: _slideUp,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Pulsing Heart Centerpiece with expanding ripple halos
                          Center(
                            child: SizedBox(
                              width: 120,
                              height: 120,
                              child: AnimatedBuilder(
                                animation: _pulseController,
                                builder: (context, child) {
                                  final p = _pulseController.value;
                                  final p2 = (p + 0.5) % 1.0;
                                  final beat =
                                      1.0 + 0.06 * math.sin(p * math.pi * 2);
                                  return Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      _RippleHalo(progress: p),
                                      _RippleHalo(progress: p2),
                                      Transform.scale(
                                        scale: beat,
                                        child: child,
                                      ),
                                    ],
                                  );
                                },
                                child: Container(
                                  width: 78,
                                  height: 78,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFFFF2E7E),
                                        Color(0xFFFF6B9D),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.pinkAccent
                                            .withValues(alpha: 0.38),
                                        blurRadius: 22,
                                        offset: const Offset(0, 8),
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.favorite_rounded,
                                    size: 38,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: Column(
                              key: ValueKey(lang.languageCode),
                              children: [
                                Text(
                                  lang.tr('welcome_to_in_love'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.pinkAccent,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  lang.tr('choose_language_subtitle'),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 32),

                          // Single sleek Language Selector Box
                          InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => showLanguagePickerSheet(context),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? colors.surface.withValues(alpha: 0.78)
                                    : Colors.white.withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.pinkAccent
                                      .withValues(alpha: isDark ? 0.35 : 0.25),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.pinkAccent.withValues(
                                      alpha: isDark ? 0.12 : 0.08,
                                    ),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.language_rounded,
                                    color: Colors.pinkAccent,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    current.flag,
                                    style: const TextStyle(fontSize: 22),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          lang.tr('language'),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${current.nativeName} (${current.englishName})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w600,
                                            color: colors.onSurface,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),

                          // Vibrant Next CTA button
                          Container(
                            height: 54,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFF2E7E), Color(0xFFFF6192)],
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                              ),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      Colors.pinkAccent.withValues(alpha: 0.34),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: widget.onNext,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      lang.tr('next'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 20,
                                      color: Colors.white,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RippleHalo extends StatelessWidget {
  final double progress;

  const _RippleHalo({required this.progress});

  @override
  Widget build(BuildContext context) {
    final size = 78 + (progress * 44);
    final opacity = (1.0 - progress).clamp(0.0, 1.0) * 0.28;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.pinkAccent.withValues(alpha: opacity),
          width: 2,
        ),
      ),
    );
  }
}

class _HeartParticle {
  final double xFraction;
  final double startPhase;
  final double speed;
  final double size;
  final double swayAmplitude;
  final double swayFrequency;
  final double maxOpacity;
  final bool filled;
  final double tilt;

  const _HeartParticle({
    required this.xFraction,
    required this.startPhase,
    required this.speed,
    required this.size,
    required this.swayAmplitude,
    required this.swayFrequency,
    required this.maxOpacity,
    required this.filled,
    required this.tilt,
  });
}

class _FloatingHeartsPainter extends CustomPainter {
  final double progress;
  final List<_HeartParticle> particles;
  final bool isDark;

  const _FloatingHeartsPainter({
    required this.progress,
    required this.particles,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Gently drifting soft ambient glow orbs
    final orb1Center = Offset(
      size.width * (0.20 + 0.08 * math.sin(progress * math.pi * 2)),
      size.height * (0.18 + 0.05 * math.cos(progress * math.pi * 2)),
    );
    final orb2Center = Offset(
      size.width * (0.82 + 0.07 * math.cos(progress * math.pi * 2)),
      size.height * (0.78 + 0.06 * math.sin(progress * math.pi * 2)),
    );

    final orbRadius = math.max(size.width, size.height) * 0.42;
    canvas.drawCircle(
      orb1Center,
      orbRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.pinkAccent.withValues(alpha: isDark ? 0.16 : 0.14),
            Colors.pinkAccent.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: orb1Center, radius: orbRadius)),
    );
    canvas.drawCircle(
      orb2Center,
      orbRadius * 0.9,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF6B9D).withValues(alpha: isDark ? 0.14 : 0.12),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: orb2Center, radius: orbRadius * 0.9),
        ),
    );

    // 2. Smooth rising floating hearts
    for (final p in particles) {
      final cycle = (p.startPhase + progress * p.speed) % 1.0;
      final y = size.height * (1.08 - cycle * 1.18);
      final sway = math.sin(cycle * math.pi * 2 * p.swayFrequency) *
          p.swayAmplitude;
      final x = size.width * p.xFraction + sway;

      // Smooth fade-in near bottom and fade-out near top
      double fade = 1.0;
      if (cycle < 0.14) {
        fade = cycle / 0.14;
      } else if (cycle > 0.80) {
        fade = (1.0 - cycle) / 0.20;
      }
      final opacity =
          (p.maxOpacity * fade * (isDark ? 1.15 : 1.0)).clamp(0.0, 0.35);
      if (opacity <= 0.005) continue;

      final color = p.filled
          ? Colors.pinkAccent.withValues(alpha: opacity)
          : const Color(0xFFFF6B9D).withValues(alpha: opacity * 1.15);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.tilt + math.sin(cycle * math.pi * 2) * 0.14);
      _drawHeart(canvas, p.size, color, p.filled);
      canvas.restore();
    }
  }

  void _drawHeart(Canvas canvas, double s, Color color, bool filled) {
    final half = s / 2;
    final path = Path()
      ..moveTo(0, half * 0.65)
      ..cubicTo(
        -half * 1.15,
        half * 0.05,
        -half * 1.1,
        -half * 0.85,
        0,
        -half * 0.30,
      )
      ..cubicTo(
        half * 1.1,
        -half * 0.85,
        half * 1.15,
        half * 0.05,
        0,
        half * 0.65,
      )
      ..close();

    final paint = Paint()
      ..color = color
      ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = filled ? 0 : 1.6;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _FloatingHeartsPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.isDark != isDark;
}
