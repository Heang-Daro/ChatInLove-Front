import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared system overlay style for welcome/auth screens so dark mode matches
/// `#1A0B14` on Web/PWA (instead of pink) and stays transparent on native.
SystemUiOverlayStyle welcomeSystemOverlayStyle(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: kIsWeb
        ? (isDark ? const Color(0xFF1A0B14) : Colors.white)
        : Colors.transparent,
    statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
  );
}

class WelcomeBackground extends StatefulWidget {
  final Widget? child;

  const WelcomeBackground({super.key, this.child});

  @override
  State<WelcomeBackground> createState() => _WelcomeBackgroundState();
}

class _WelcomeBackgroundState extends State<WelcomeBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bgController;

  static final List<HeartParticle> _particles = List.generate(18, (i) {
    final rng = math.Random(42 + i * 17);
    return HeartParticle(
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
  }

  @override
  void dispose() {
    _bgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final backgroundPainter = Container(
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? null : colors.surface,
        gradient: isDark
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF1A0B14),
                  Color(0xFF19131D),
                  Color(0xFF140A12),
                ],
              )
            : null,
      ),
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _bgController,
          builder: (context, _) {
            return CustomPaint(
              painter: FloatingHeartsPainter(
                progress: _bgController.value,
                particles: _particles,
                isDark: isDark,
              ),
            );
          },
        ),
      ),
    );

    if (widget.child == null) {
      return backgroundPainter;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: backgroundPainter),
        widget.child!,
      ],
    );
  }
}

class PulsingHeartLogo extends StatefulWidget {
  final double size;

  const PulsingHeartLogo({super.key, this.size = 78});

  @override
  State<PulsingHeartLogo> createState() => _PulsingHeartLogoState();
}

class _PulsingHeartLogoState extends State<PulsingHeartLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outerSize = widget.size * 1.54;
    return SizedBox(
      width: outerSize,
      height: outerSize,
      child: AnimatedBuilder(
        animation: _pulseController,
        builder: (context, child) {
          final p = _pulseController.value;
          final p2 = (p + 0.5) % 1.0;
          final beat = 1.0 + 0.06 * math.sin(p * math.pi * 2);
          return Stack(
            alignment: Alignment.center,
            children: [
              _RippleHalo(progress: p, baseSize: widget.size),
              _RippleHalo(progress: p2, baseSize: widget.size),
              Transform.scale(
                scale: beat,
                child: child,
              ),
            ],
          );
        },
        child: Container(
          width: widget.size,
          height: widget.size,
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
                color: Colors.pinkAccent.withValues(alpha: 0.38),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Icon(
            Icons.favorite_rounded,
            size: widget.size * 0.48,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _RippleHalo extends StatelessWidget {
  final double progress;
  final double baseSize;

  const _RippleHalo({required this.progress, required this.baseSize});

  @override
  Widget build(BuildContext context) {
    final size = baseSize + (progress * 44);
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

class HeartParticle {
  final double xFraction;
  final double startPhase;
  final double speed;
  final double size;
  final double swayAmplitude;
  final double swayFrequency;
  final double maxOpacity;
  final bool filled;
  final double tilt;

  const HeartParticle({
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

class FloatingHeartsPainter extends CustomPainter {
  final double progress;
  final List<HeartParticle> particles;
  final bool isDark;

  const FloatingHeartsPainter({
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
  bool shouldRepaint(covariant FloatingHeartsPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.isDark != isDark;
}
