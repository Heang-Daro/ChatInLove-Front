import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../provider/LanguageProvider.dart';

/// 5-second 9:16 mobile app Clash of Clans stylized cloud transition animation.
/// - 0 to 2s: Thick fluffy white and soft lavender clouds swirl gently, covering the screen.
/// - 2s mark: Golden sparkle flashes in the center.
/// - 2 to 5s: Clouds rapidly part and sweep outward to reveal glowing soft-white and light-pink gradient screen.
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
  late final AnimationController _mainTransitionController;
  late final AnimationController _spyglassController;

  @override
  void initState() {
    super.initState();

    // 5-second complete sequence
    _mainTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );

    _spyglassController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    if (widget.isSearching) {
      _mainTransitionController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant CocCloudSearchOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSearching && !oldWidget.isSearching) {
      _mainTransitionController.forward(from: 0.0);
    } else if (!widget.isSearching && oldWidget.isSearching) {
      _mainTransitionController.reset();
    }
  }

  @override
  void dispose() {
    _mainTransitionController.dispose();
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
          child: AnimatedBuilder(
            animation: _mainTransitionController,
            builder: (context, _) {
              final double t = _mainTransitionController.value;

              // Timeline calculation:
              // 0.0 to 0.4 (0-2s): Swirling clouds cover screen
              // 0.4 (2s mark): Golden sparkle flashes in center
              // 0.4 to 1.0 (2-5s): Clouds sweep outward, revealing soft white-pink gradient

              final double sparkleScale = (t >= 0.36 && t <= 0.48)
                  ? math.sin((t - 0.36) / 0.12 * math.pi)
                  : 0.0;

              final double cloudPartProgress =
                  (t > 0.4) ? ((t - 0.4) / 0.6).clamp(0.0, 1.0) : 0.0;

              final double partedCurve =
                  Curves.easeOutCubic.transform(cloudPartProgress);

              return Stack(
                fit: StackFit.expand,
                children: [
                  // ── 1. Revealed Soft White & Light Pink Gradient Screen ───
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: isDark
                            ? [
                                const Color(0xFF1E1A28),
                                const Color(0xFF121018),
                              ]
                            : [
                                const Color(0xFFFFF9FC),
                                const Color(0xFFFFF0F5),
                              ],
                      ),
                    ),
                  ),

                  // ── 2. Swirling & Parting Fluffy Lavender Clouds Layer ────
                  CustomPaint(
                    painter: _SwirlingCloudClustersPainter(
                      timeProgress: t,
                      partProgress: partedCurve,
                      isDark: isDark,
                      primaryColor: colorScheme.primary,
                    ),
                  ),

                  // ── 3. Golden Sparkle Flash (2s Mark) ────────────────────
                  if (sparkleScale > 0)
                    Center(
                      child: Transform.scale(
                        scale: sparkleScale * 1.8,
                        child: CustomPaint(
                          size: const Size(90, 90),
                          painter: _GoldenSparklePainter(),
                        ),
                      ),
                    ),

                  // ── 4. Floating Center 3D Spyglass Radar (First 2.5s) ─────
                  if (cloudPartProgress < 0.85)
                    Center(
                      child: Opacity(
                        opacity: (1.0 - (cloudPartProgress / 0.85))
                            .clamp(0.0, 1.0),
                        child: AnimatedBuilder(
                          animation: _spyglassController,
                          builder: (context, _) {
                            final spyProgress = _spyglassController.value;
                            final angle = spyProgress * math.pi * 2;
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
                                        progress: spyProgress,
                                        color: colorScheme.primary,
                                      ),
                                      _PulseWaveRing(
                                        progress: (spyProgress + 0.5) % 1.0,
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
                                                lensColor: colorScheme
                                                    .primaryContainer,
                                                sweepProgress: spyProgress,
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
                                    color: colorScheme.surface
                                        .withValues(alpha: 0.95),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: colorScheme.outlineVariant
                                          .withValues(alpha: 0.5),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.08),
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
                    ),
                ],
              );
            },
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

class _SwirlingCloudClustersPainter extends CustomPainter {
  final double timeProgress;
  final double partProgress;
  final bool isDark;
  final Color primaryColor;

  _SwirlingCloudClustersPainter({
    required this.timeProgress,
    required this.partProgress,
    required this.isDark,
    required this.primaryColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (partProgress >= 0.99) return;

    final swirlAngle = timeProgress * math.pi * 1.5;
    final shiftX = math.cos(swirlAngle) * 22.0;
    final shiftY = math.sin(swirlAngle) * 16.0;

    // Parting displacement vectors (sweeping outward left/right)
    final sweepLeft = -size.width * 0.85 * partProgress;
    final sweepRight = size.width * 0.85 * partProgress;

    // Cloud palette: Thick fluffy white and soft lavender
    final backCloudPaint = Paint()
      ..color = (isDark ? const Color(0xFF2E243D) : const Color(0xFFE8E0FC))
          .withValues(alpha: (1.0 - partProgress).clamp(0.0, 0.95));

    final midCloudPaint = Paint()
      ..color = (isDark ? const Color(0xFF3B2F4C) : const Color(0xFFF2ECFF))
          .withValues(alpha: (1.0 - partProgress).clamp(0.0, 0.96));

    final frontCloudPaint = Paint()
      ..color = (isDark ? const Color(0xFF483A5D) : Colors.white)
          .withValues(alpha: (1.0 - partProgress).clamp(0.0, 0.98));

    // ── Left Wing Cloud Clusters ─────────────────────────────────────────
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.2 + shiftX + sweepLeft, size.height * 0.22 + shiftY),
      135,
      backCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.15 - shiftX + sweepLeft, size.height * 0.52 - shiftY),
      145,
      midCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.25 + shiftX + sweepLeft, size.height * 0.82 + shiftY),
      150,
      frontCloudPaint,
    );

    // ── Right Wing Cloud Clusters ────────────────────────────────────────
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.8 - shiftX + sweepRight, size.height * 0.28 - shiftY),
      140,
      backCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.85 + shiftX + sweepRight, size.height * 0.58 + shiftY),
      150,
      midCloudPaint,
    );
    _drawCloudCluster(
      canvas,
      Offset(size.width * 0.75 - shiftX + sweepRight, size.height * 0.88 - shiftY),
      145,
      frontCloudPaint,
    );
  }

  void _drawCloudCluster(
      Canvas canvas, Offset center, double radius, Paint paint) {
    canvas.drawCircle(center, radius * 0.58, paint);
    canvas.drawCircle(
      Offset(center.dx - radius * 0.44, center.dy + radius * 0.14),
      radius * 0.44,
      paint,
    );
    canvas.drawCircle(
      Offset(center.dx + radius * 0.46, center.dy + radius * 0.12),
      radius * 0.46,
      paint,
    );
    canvas.drawCircle(
      Offset(center.dx, center.dy - radius * 0.24),
      radius * 0.48,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _SwirlingCloudClustersPainter oldDelegate) =>
      oldDelegate.timeProgress != timeProgress ||
      oldDelegate.partProgress != partProgress ||
      oldDelegate.isDark != isDark;
}

class _GoldenSparklePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final sparklePaint = Paint()
      ..color = const Color(0xFFFFD700)
      ..style = PaintingStyle.fill;

    final glowPaint = Paint()
      ..color = const Color(0xFFFFC107).withValues(alpha: 0.45)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);

    canvas.drawCircle(center, radius * 0.6, glowPaint);

    final path = Path();
    for (int i = 0; i < 8; i++) {
      final angle = (i * math.pi / 4);
      final r = (i % 2 == 0) ? radius : radius * 0.32;
      final x = center.dx + math.cos(angle) * r;
      final y = center.dy + math.sin(angle) * r;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    canvas.drawPath(path, sparklePaint);
  }

  @override
  bool shouldRepaint(covariant _GoldenSparklePainter oldDelegate) => false;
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

    // ── 5. Crystal Glare / Reflection Arc ──────────────────────────────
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
