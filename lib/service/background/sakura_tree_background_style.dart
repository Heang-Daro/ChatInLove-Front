import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Organic Sakura Tree Branch with Gentle Falling Petals.
class SakuraTreeBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'sakura_tree_petals';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('sakura_tree_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Sakura blossoms with gentle falling petals';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? const [Color(0xFF1A0C18), Color(0xFF291024)]
              : const [Color(0xFFFFF0F4), Color(0xFFFFE4EC)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: _ThumbnailSakuraBranchPainter(isDark: isDark),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: (isDark ? Colors.black : Colors.white)
                  .withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: Colors.pinkAccent.withValues(alpha: 0.4),
              ),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.park_rounded, color: Colors.pinkAccent, size: 12),
                SizedBox(width: 4),
                Text(
                  'Tree',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.pinkAccent,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget buildBackgroundLayer(BuildContext context, {Color? customColor}) {
    return const _SakuraAnimatedCanvas();
  }
}

class _SakuraAnimatedCanvas extends StatefulWidget {
  const _SakuraAnimatedCanvas();

  @override
  State<_SakuraAnimatedCanvas> createState() => _SakuraAnimatedCanvasState();
}

class _SakuraAnimatedCanvasState extends State<_SakuraAnimatedCanvas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? const [Color(0xFF160A15), Color(0xFF260F22), Color(0xFF1B0C18)]
                : const [Color(0xFFFFF0F4), Color(0xFFFFE4EC), Color(0xFFFFF7FA)],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              size: Size.infinite,
              painter: _SakuraScenePainter(
                progress: _controller.value,
                isDark: isDark,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PetalParticle {
  final double startX;
  final double speedY;
  final double radius;
  final double swaySpeed;
  final double swayPhase;
  final double rotationSpeed;

  const _PetalParticle({
    required this.startX,
    required this.speedY,
    required this.radius,
    required this.swaySpeed,
    required this.swayPhase,
    required this.rotationSpeed,
  });
}

class _SakuraScenePainter extends CustomPainter {
  final double progress;
  final bool isDark;

  _SakuraScenePainter({required this.progress, required this.isDark});

  // 18 lightweight petal particles for smooth 60fps performance
  static const List<_PetalParticle> _particles = [
    _PetalParticle(startX: 0.92, speedY: 0.90, radius: 7.5, swaySpeed: 1.2, swayPhase: 0.0, rotationSpeed: 1.4),
    _PetalParticle(startX: 0.85, speedY: 1.10, radius: 9.0, swaySpeed: 1.6, swayPhase: 0.3, rotationSpeed: 2.0),
    _PetalParticle(startX: 0.78, speedY: 0.82, radius: 6.5, swaySpeed: 1.0, swayPhase: 0.7, rotationSpeed: 1.1),
    _PetalParticle(startX: 0.95, speedY: 1.20, radius: 8.0, swaySpeed: 1.8, swayPhase: 0.2, rotationSpeed: 2.2),
    _PetalParticle(startX: 0.70, speedY: 0.95, radius: 10.0, swaySpeed: 1.1, swayPhase: 0.5, rotationSpeed: 1.3),
    _PetalParticle(startX: 0.88, speedY: 1.05, radius: 7.0, swaySpeed: 1.5, swayPhase: 0.8, rotationSpeed: 1.8),
    _PetalParticle(startX: 0.62, speedY: 0.88, radius: 8.5, swaySpeed: 1.3, swayPhase: 0.1, rotationSpeed: 1.5),
    _PetalParticle(startX: 0.98, speedY: 1.15, radius: 6.0, swaySpeed: 1.7, swayPhase: 0.4, rotationSpeed: 2.1),
    _PetalParticle(startX: 0.75, speedY: 0.92, radius: 9.5, swaySpeed: 1.2, swayPhase: 0.9, rotationSpeed: 1.2),
    _PetalParticle(startX: 0.82, speedY: 1.02, radius: 7.2, swaySpeed: 1.4, swayPhase: 0.6, rotationSpeed: 1.7),
    _PetalParticle(startX: 0.55, speedY: 0.85, radius: 8.0, swaySpeed: 1.1, swayPhase: 0.35, rotationSpeed: 1.4),
    _PetalParticle(startX: 0.90, speedY: 1.25, radius: 6.8, swaySpeed: 1.9, swayPhase: 0.75, rotationSpeed: 2.3),
    _PetalParticle(startX: 0.68, speedY: 0.98, radius: 9.0, swaySpeed: 1.3, swayPhase: 0.15, rotationSpeed: 1.6),
    _PetalParticle(startX: 0.80, speedY: 1.08, radius: 7.8, swaySpeed: 1.5, swayPhase: 0.45, rotationSpeed: 1.9),
    _PetalParticle(startX: 0.58, speedY: 0.91, radius: 8.2, swaySpeed: 1.2, swayPhase: 0.85, rotationSpeed: 1.3),
    _PetalParticle(startX: 0.94, speedY: 1.18, radius: 6.2, swaySpeed: 1.8, swayPhase: 0.25, rotationSpeed: 2.0),
    _PetalParticle(startX: 0.73, speedY: 0.87, radius: 10.2, swaySpeed: 1.0, swayPhase: 0.65, rotationSpeed: 1.1),
    _PetalParticle(startX: 0.86, speedY: 1.00, radius: 7.4, swaySpeed: 1.4, swayPhase: 0.05, rotationSpeed: 1.6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // ── 1. Draw Organic Sakura Branch (Top Right Corner) ─────────────────
    _drawSakuraBranch(canvas, size);

    // ── 2. Draw Layered Blossom Clusters on Branch ───────────────────────
    _drawBranchBlossoms(canvas, size);

    // ── 3. Draw Animated Drifting Falling Petals ─────────────────────────
    _drawFallingPetals(canvas, size);
  }

  void _drawSakuraBranch(Canvas canvas, Size size) {
    final branchPaint = Paint()
      ..color = (isDark ? const Color(0xFF3D1E2A) : const Color(0xFF5A3B31))
          .withValues(alpha: isDark ? 0.55 : 0.45)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Main Branch Path
    final mainBranch = Path()
      ..moveTo(size.width * 1.02, size.height * 0.01)
      ..cubicTo(
        size.width * 0.88,
        size.height * 0.04,
        size.width * 0.75,
        size.height * 0.10,
        size.width * 0.58,
        size.height * 0.16,
      );
    branchPaint.strokeWidth = 6.0;
    canvas.drawPath(mainBranch, branchPaint);

    // Secondary Twig 1
    final twig1 = Path()
      ..moveTo(size.width * 0.82, size.height * 0.07)
      ..cubicTo(
        size.width * 0.76,
        size.height * 0.14,
        size.width * 0.70,
        size.height * 0.20,
        size.width * 0.65,
        size.height * 0.24,
      );
    branchPaint.strokeWidth = 3.5;
    canvas.drawPath(twig1, branchPaint);

    // Secondary Twig 2
    final twig2 = Path()
      ..moveTo(size.width * 0.92, size.height * 0.03)
      ..cubicTo(
        size.width * 0.86,
        size.height * 0.09,
        size.width * 0.83,
        size.height * 0.13,
        size.width * 0.80,
        size.height * 0.16,
      );
    branchPaint.strokeWidth = 2.8;
    canvas.drawPath(twig2, branchPaint);
  }

  void _drawBranchBlossoms(Canvas canvas, Size size) {
    final Color petalColor =
        (isDark ? const Color(0xFFFF80AB) : const Color(0xFFFF4081))
            .withValues(alpha: isDark ? 0.42 : 0.38);

    final petalPaint = Paint()..color = petalColor;

    // Blossom cluster centers along branch nodes
    final List<({Offset pos, double radius})> clusters = [
      (pos: Offset(size.width * 0.92, size.height * 0.03), radius: 8.5),
      (pos: Offset(size.width * 0.84, size.height * 0.06), radius: 10.0),
      (pos: Offset(size.width * 0.76, size.height * 0.10), radius: 9.0),
      (pos: Offset(size.width * 0.68, size.height * 0.13), radius: 8.0),
      (pos: Offset(size.width * 0.60, size.height * 0.16), radius: 7.5),
      (pos: Offset(size.width * 0.75, size.height * 0.15), radius: 8.0),
      (pos: Offset(size.width * 0.66, size.height * 0.23), radius: 7.0),
    ];

    for (final c in clusters) {
      _draw5PetalFlower(canvas, c.pos, c.radius, petalPaint);
    }
  }

  void _draw5PetalFlower(
      Canvas canvas, Offset center, double radius, Paint paint) {
    canvas.save();
    canvas.translate(center.dx, center.dy);

    for (int i = 0; i < 5; i++) {
      canvas.save();
      canvas.rotate((i * 72) * math.pi / 180);

      final path = Path()
        ..moveTo(0, 0)
        ..cubicTo(-radius * 0.4, -radius * 0.6, -radius * 0.5, -radius * 1.1, 0,
            -radius * 1.2)
        ..cubicTo(
            radius * 0.5, -radius * 1.1, radius * 0.4, -radius * 0.6, 0, 0);

      canvas.drawPath(path, paint);
      canvas.restore();
    }

    // Yellow/Golden center dot
    final centerPaint = Paint()
      ..color = const Color(0xFFFFD700).withValues(alpha: paint.color.a * 0.9);
    canvas.drawCircle(Offset.zero, radius * 0.24, centerPaint);

    canvas.restore();
  }

  void _drawFallingPetals(Canvas canvas, Size size) {
    final Color petalColor =
        isDark ? const Color(0xFFFF80AB) : const Color(0xFFFF4081);

    for (int i = 0; i < _particles.length; i++) {
      final p = _particles[i];
      final yProgress = (progress * p.speedY + i * 0.055) % 1.0;
      final y = yProgress * (size.height + 60) - 30;

      // Diagonal drift down-left from top right branch
      final x = size.width * p.startX -
          y * 0.3 +
          math.sin((progress * p.swaySpeed + p.swayPhase) * math.pi * 2) * 20.0;

      final rotation =
          (progress * p.rotationSpeed + p.swayPhase) * math.pi * 2;

      // Soft fade out at bottom edge
      final fade = (1.0 - (y / size.height).clamp(0.7, 1.0) / 1.0) * 0.72;
      final opacity = (0.2 + fade * 0.6).clamp(0.1, 0.85);

      final paint = Paint()
        ..color = petalColor.withValues(alpha: opacity)
        ..style = PaintingStyle.fill;

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rotation);

      final Path notchedPetal = _createNotchedPetalPath(p.radius);
      canvas.drawPath(notchedPetal, paint);

      canvas.restore();
    }
  }

  Path _createNotchedPetalPath(double r) {
    return Path()
      ..moveTo(0, r)
      ..cubicTo(-r * 0.6, r * 0.4, -r * 0.8, -r * 0.5, -r * 0.25, -r)
      ..lineTo(0, -r * 0.68)
      ..lineTo(r * 0.25, -r)
      ..cubicTo(r * 0.8, -r * 0.5, r * 0.6, r * 0.4, 0, r);
  }

  @override
  bool shouldRepaint(covariant _SakuraScenePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}

class _ThumbnailSakuraBranchPainter extends CustomPainter {
  final bool isDark;

  _ThumbnailSakuraBranchPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final branchPaint = Paint()
      ..color = (isDark ? const Color(0xFF3D1E2A) : const Color(0xFF5A3B31))
          .withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    final branch = Path()
      ..moveTo(size.width, 0)
      ..cubicTo(size.width * 0.8, size.height * 0.2, size.width * 0.6,
          size.height * 0.35, size.width * 0.4, size.height * 0.45);
    canvas.drawPath(branch, branchPaint);

    final petalPaint = Paint()
      ..color = (isDark ? const Color(0xFFFF80AB) : const Color(0xFFFF4081))
          .withValues(alpha: 0.6);

    // Mini blossom clusters
    canvas.drawCircle(
        Offset(size.width * 0.82, size.height * 0.18), 5, petalPaint);
    canvas.drawCircle(
        Offset(size.width * 0.62, size.height * 0.32), 6, petalPaint);
    canvas.drawCircle(
        Offset(size.width * 0.45, size.height * 0.42), 4, petalPaint);

    // 3 Falling Petals
    canvas.drawCircle(
        Offset(size.width * 0.35, size.height * 0.65), 3, petalPaint);
    canvas.drawCircle(
        Offset(size.width * 0.20, size.height * 0.80), 2.5, petalPaint);
    canvas.drawCircle(
        Offset(size.width * 0.55, size.height * 0.75), 3.5, petalPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
