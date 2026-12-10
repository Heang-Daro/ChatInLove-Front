import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../provider/LanguageProvider.dart';

/// Clash of Clans-style Cloud Transition and Clean 3D Spyglass Overlay for Search Page.
/// Shows layered drifting clouds & sweeping floating telescope while [isSearching] is true.
class CocCloudSearchOverlay extends StatefulWidget {
  final bool isSearching;
  final String? statusText;

  const CocCloudSearchOverlay({
    super.key,
    required this.isSearching,
    this.statusText,
  });

  @override
  State<CocCloudSearchOverlay> createState() => _CocCloudSearchOverlayState();
}

class _CocCloudSearchOverlayState extends State<CocCloudSearchOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _cloudController;
  late final AnimationController _spyglassController;

  @override
  void initState() {
    super.initState();
    _cloudController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat(reverse: true);

    _spyglassController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _cloudController.dispose();
    _spyglassController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = context.watch<LanguageProvider>();

    final displayStatus = widget.statusText ?? lang.tr('searching');

    return IgnorePointer(
      ignoring: !widget.isSearching,
      child: AnimatedOpacity(
        opacity: widget.isSearching ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
        child: RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Drifting Clouds Layer (Clash of Clans Transition)
              AnimatedBuilder(
                animation: _cloudController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _DriftingCloudsPainter(
                      progress: _cloudController.value,
                      isDark: isDark,
                      primaryColor: colorScheme.primary,
                    ),
                  );
                },
              ),

              // 2. Center Floating 3D Spyglass (No White Box, No Crosshair)
              Center(
                child: AnimatedBuilder(
                  animation: _spyglassController,
                  builder: (context, _) {
                    final t = _spyglassController.value;
                    final angle = t * math.pi * 2;
                    final offsetX = math.cos(angle) * 14.0;
                    final offsetY = math.sin(angle) * 10.0;
                    final tilt = math.sin(angle) * 0.18;

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 140,
                          height: 140,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              _PulseWaveRing(
                                progress: t,
                                color: colorScheme.primary,
                              ),
                              _PulseWaveRing(
                                progress: (t + 0.5) % 1.0,
                                color: colorScheme.primary,
                              ),
                              Transform.translate(
                                offset: Offset(offsetX, offsetY),
                                child: Transform.rotate(
                                  angle: tilt,
                                  child: SizedBox(
                                    width: 86,
                                    height: 86,
                                    child: CustomPaint(
                                      painter: _SpyglassPainter(
                                        accentColor: colorScheme.primary,
                                        lensColor: colorScheme.primaryContainer,
                                        sweepProgress: t,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surface.withValues(alpha: 0.95),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.5),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Text(
                            displayStatus,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              height: 1.35,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PulseWaveRing extends StatelessWidget {
  final double progress;
  final Color color;

  const _PulseWaveRing({required this.progress, required this.color});

  @override
  Widget build(BuildContext context) {
    final scale = 0.55 + (progress * 0.75);
    final opacity = (1.0 - progress).clamp(0.0, 1.0) * 0.35;

    return Transform.scale(
      scale: scale,
      child: Container(
        width: 130,
        height: 130,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: color.withValues(alpha: opacity),
            width: 2.5,
          ),
        ),
      ),
    );
  }
}

class _DriftingCloudsPainter extends CustomPainter {
  final double progress;
  final bool isDark;
  final Color primaryColor;

  _DriftingCloudsPainter({
    required this.progress,
    required this.isDark,
    required this.primaryColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? [const Color(0xFF1A2234), const Color(0xFF121622)]
            : [const Color(0xFFD6EEFF), const Color(0xFFF3F9FF)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final shift = (progress - 0.5) * 36.0;

    final backCloudPaint = Paint()
      ..color = (isDark ? const Color(0xFF28324A) : const Color(0xFFE6F3FF))
          .withValues(alpha: 0.92);

    final frontCloudPaint = Paint()
      ..color = (isDark ? const Color(0xFF323E59) : Colors.white)
          .withValues(alpha: 0.96);

    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.2 + shift, size.height * 0.25),
      110,
      backCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.8 - shift, size.height * 0.32),
      125,
      backCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.5 + shift * 0.7, size.height * 0.72),
      140,
      backCloudPaint,
    );

    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.12 - shift, size.height * 0.48),
      115,
      frontCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.88 + shift, size.height * 0.52),
      120,
      frontCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.48 - shift * 0.6, size.height * 0.16),
      105,
      frontCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.52 + shift * 0.6, size.height * 0.85),
      125,
      frontCloudPaint,
    );
  }

  void _drawCloudCluster(
      Canvas canvas, Offset center, double radius, Paint paint) {
    canvas.drawCircle(center, radius * 0.55, paint);
    canvas.drawCircle(
      Offset(center.dx - radius * 0.42, center.dy + radius * 0.12),
      radius * 0.42,
      paint,
    );
    canvas.drawCircle(
      Offset(center.dx + radius * 0.45, center.dy + radius * 0.10),
      radius * 0.44,
      paint,
    );
    canvas.drawCircle(
      Offset(center.dx, center.dy - radius * 0.22),
      radius * 0.46,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _DriftingCloudsPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.isDark != isDark;
}

class _SpyglassPainter extends CustomPainter {
  final Color accentColor;
  final Color lensColor;
  final double sweepProgress;

  _SpyglassPainter({
    required this.accentColor,
    required this.lensColor,
    required this.sweepProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.42, size.height * 0.42);
    final radius = size.width * 0.32;

    // ── 1. Metallic Handle ──────────────────────────────────────────────
    final handlePaint = Paint()
      ..shader = LinearGradient(
        colors: [accentColor, accentColor.withValues(alpha: 0.75)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..strokeWidth = 9.0
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(center.dx + radius * 0.7, center.dy + radius * 0.7),
      Offset(size.width * 0.88, size.height * 0.88),
      handlePaint,
    );

    // Golden Joint Accent Ring
    final goldPaint = Paint()
      ..color = const Color(0xFFFFB703)
      ..strokeWidth = 10.0
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(center.dx + radius * 0.65, center.dy + radius * 0.65),
      Offset(center.dx + radius * 0.80, center.dy + radius * 0.80),
      goldPaint,
    );

    // ── 2. Glass Lens Base Fill ─────────────────────────────────────────
    final lensFillPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          lensColor.withValues(alpha: 0.85),
          accentColor.withValues(alpha: 0.25),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawCircle(center, radius, lensFillPaint);

    // ── 3. Rotating Radar Sweep Beam ────────────────────────────────────
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(sweepProgress * math.pi * 2);

    final radarSweepPaint = Paint()
      ..shader = SweepGradient(
        colors: [
          accentColor.withValues(alpha: 0.0),
          accentColor.withValues(alpha: 0.45),
        ],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius));

    canvas.drawCircle(Offset.zero, radius, radarSweepPaint);
    canvas.restore();

    // ── 4. Outer Glass Rim Ring ─────────────────────────────────────────
    final rimPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;

    canvas.drawCircle(center, radius, rimPaint);

    // ── 5. Crystal Glare / Reflection Arc (No 'X' / Crosshair lines) ───
    final glarePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final glarePath = Path()
      ..addArc(
        Rect.fromCircle(center: center, radius: radius * 0.78),
        -math.pi * 0.8,
        math.pi * 0.45,
      );

    canvas.drawPath(glarePath, glarePaint);
  }

  @override
  bool shouldRepaint(covariant _SpyglassPainter oldDelegate) {
    return oldDelegate.sweepProgress != sweepProgress;
  }
}
