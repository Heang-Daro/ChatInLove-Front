import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Photorealistic 35mm f/2.8 Macro Rain Water Droplets & Condensation Beads Strategy.
/// - Light Mode: Fresh sky-blue and soft cream daylight bokeh.
/// - Dark Mode: Deep moody dark blue, indigo, and soft ambient warm golden bokeh lights at dusk.
class WaterDropletsBackgroundStyle implements AppBackgroundStyle {
  const WaterDropletsBackgroundStyle();

  @override
  String get id => 'water_droplets';

  @override
  String title(BuildContext context) {
    return context.watch<LanguageProvider>().tr('water_droplets_bg');
  }

  @override
  String subtitle(BuildContext context) =>
      'Macro rain water droplets and condensation beads on clear glass.';

  @override
  bool get requiresColorPicker => false;

  @override
  Widget buildBackgroundLayer(BuildContext context, {Color? customColor}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _WaterDropletsAnimationWidget(isDark: isDark);
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF0F172A), const Color(0xFF1E1B4B)]
              : [const Color(0xFFE8F4FC), const Color(0xFFF7F3EE)],
        ),
      ),
      child: Stack(
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: _WaterDropletsPainter(
              timeProgress: 0.25,
              isDark: isDark,
            ),
          ),
          Center(
            child: Icon(
              Icons.water_drop_rounded,
              color: isDark ? Colors.amberAccent : Colors.pinkAccent,
              size: 28,
            ),
          ),
        ],
      ),
    );
  }
}

class _WaterDropletsAnimationWidget extends StatefulWidget {
  final bool isDark;

  const _WaterDropletsAnimationWidget({required this.isDark});

  @override
  State<_WaterDropletsAnimationWidget> createState() =>
      __WaterDropletsAnimationWidgetState();
}

class __WaterDropletsAnimationWidgetState
    extends State<_WaterDropletsAnimationWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return CustomPaint(
          size: Size.infinite,
          painter: _WaterDropletsPainter(
            timeProgress: _controller.value,
            isDark: widget.isDark,
          ),
        );
      },
    );
  }
}

class _WaterDropletData {
  final double rx;
  final double ry;
  final double radius;
  final bool hasGlint;

  const _WaterDropletData({
    required this.rx,
    required this.ry,
    required this.radius,
    this.hasGlint = false,
  });
}

class _WaterDropletsPainter extends CustomPainter {
  final double timeProgress;
  final bool isDark;

  _WaterDropletsPainter({
    required this.timeProgress,
    required this.isDark,
  });

  // Multitudes of rain droplets ranging from micro mist beads to large bulbous drops
  static const List<_WaterDropletData> _droplets = [
    _WaterDropletData(rx: 0.12, ry: 0.15, radius: 20.0, hasGlint: true),
    _WaterDropletData(rx: 0.28, ry: 0.08, radius: 8.5),
    _WaterDropletData(rx: 0.45, ry: 0.18, radius: 28.0, hasGlint: true),
    _WaterDropletData(rx: 0.68, ry: 0.12, radius: 12.0),
    _WaterDropletData(rx: 0.85, ry: 0.22, radius: 22.0, hasGlint: true),
    _WaterDropletData(rx: 0.08, ry: 0.35, radius: 10.0),
    _WaterDropletData(rx: 0.22, ry: 0.42, radius: 32.0, hasGlint: true),
    _WaterDropletData(rx: 0.38, ry: 0.32, radius: 6.0),
    _WaterDropletData(rx: 0.58, ry: 0.40, radius: 18.0),
    _WaterDropletData(rx: 0.78, ry: 0.38, radius: 25.0, hasGlint: true),
    _WaterDropletData(rx: 0.92, ry: 0.48, radius: 9.0),
    _WaterDropletData(rx: 0.15, ry: 0.62, radius: 30.0, hasGlint: true),
    _WaterDropletData(rx: 0.32, ry: 0.58, radius: 11.0),
    _WaterDropletData(rx: 0.48, ry: 0.68, radius: 34.0, hasGlint: true),
    _WaterDropletData(rx: 0.65, ry: 0.60, radius: 7.5),
    _WaterDropletData(rx: 0.82, ry: 0.66, radius: 20.0),
    _WaterDropletData(rx: 0.10, ry: 0.82, radius: 14.0),
    _WaterDropletData(rx: 0.25, ry: 0.88, radius: 24.0, hasGlint: true),
    _WaterDropletData(rx: 0.42, ry: 0.84, radius: 9.5),
    _WaterDropletData(rx: 0.60, ry: 0.85, radius: 27.0, hasGlint: true),
    _WaterDropletData(rx: 0.75, ry: 0.92, radius: 13.0),
    _WaterDropletData(rx: 0.88, ry: 0.80, radius: 19.0),
  ];

  // Micro condensation mist beads scattered heavily across the wet glass
  static const List<Offset> _microBeads = [
    Offset(0.05, 0.10), Offset(0.18, 0.22), Offset(0.35, 0.14),
    Offset(0.52, 0.08), Offset(0.72, 0.25), Offset(0.88, 0.16),
    Offset(0.04, 0.44), Offset(0.16, 0.50), Offset(0.30, 0.46),
    Offset(0.50, 0.52), Offset(0.70, 0.48), Offset(0.84, 0.54),
    Offset(0.06, 0.72), Offset(0.20, 0.76), Offset(0.36, 0.78),
    Offset(0.54, 0.75), Offset(0.70, 0.80), Offset(0.92, 0.74),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // ── 1. Sky-Blue/Cream (Light) or Moody Indigo/Dark Blue (Dark) Gradient ──
    final bgGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: isDark
          ? [
              const Color(0xFF0F172A),
              const Color(0xFF1E1B4B),
              const Color(0xFF0B0F19),
            ]
          : [
              const Color(0xFFE8F4FC),
              const Color(0xFFF7F3EE),
              const Color(0xFFE3EFF9),
            ],
    );

    final bgPaint = Paint()..shader = bgGradient.createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bgPaint);

    // ── 2. Ambient Warm Golden (Dark/Dusk) or Sky-Blue/Cream (Light) Bokeh ──
    final primaryBokeh = Paint()
      ..color = (isDark ? const Color(0xFFFFB703) : const Color(0xFF81D4FA))
          .withValues(alpha: isDark ? 0.22 : 0.18)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 55);

    final secondaryBokeh = Paint()
      ..color = (isDark ? const Color(0xFFF59E0B) : const Color(0xFFFFECB3))
          .withValues(alpha: isDark ? 0.18 : 0.22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60);

    canvas.drawCircle(
      Offset(size.width * 0.28, size.height * 0.22),
      140,
      primaryBokeh,
    );
    canvas.drawCircle(
      Offset(size.width * 0.72, size.height * 0.68),
      160,
      secondaryBokeh,
    );
    canvas.drawCircle(
      Offset(size.width * 0.50, size.height * 0.45),
      110,
      primaryBokeh,
    );

    // ── 3. Render Micro Condensation Mist Beads ────────────────────────────
    final mistPaint = Paint()
      ..color = (isDark ? Colors.white70 : Colors.white)
          .withValues(alpha: isDark ? 0.35 : 0.45);

    for (final bead in _microBeads) {
      canvas.drawCircle(
        Offset(bead.dx * size.width, bead.dy * size.height),
        2.2,
        mistPaint,
      );
    }

    // ── 4. Render Main Rain Droplets & Sunlight Glints ─────────────────────
    final shift = math.sin(timeProgress * math.pi * 2) * 3.5;

    for (final d in _droplets) {
      final center = Offset(
        d.rx * size.width + (shift * 0.4),
        d.ry * size.height + shift,
      );
      final radius = d.radius;

      // Soft Depth-of-Field Drop Shadow (35mm f/2.8 Macro Film Look)
      final shadowPaint = Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.45 : 0.14)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.38);

      canvas.drawCircle(
        Offset(center.dx + radius * 0.16, center.dy + radius * 0.22),
        radius,
        shadowPaint,
      );

      // Droplet Outer Specular Rim
      final rimPaint = Paint()
        ..color = (isDark ? Colors.amber.shade100 : Colors.white)
            .withValues(alpha: isDark ? 0.55 : 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3;

      canvas.drawCircle(center, radius, rimPaint);

      // Liquid Refraction Lens Gradient
      final lensGradient = RadialGradient(
        center: const Alignment(-0.32, -0.32),
        radius: 0.88,
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.45 : 0.72),
          (isDark ? const Color(0xFF332E48) : const Color(0xFFD4E6F1))
              .withValues(alpha: 0.35),
          (isDark ? Colors.black : Colors.white).withValues(alpha: 0.05),
        ],
        stops: const [0.0, 0.65, 1.0],
      );

      final lensPaint = Paint()
        ..shader =
            lensGradient.createShader(Rect.fromCircle(center: center, radius: radius));

      canvas.drawCircle(center, radius, lensPaint);

      // Top Specular Highlight Glint
      final glintPaint = Paint()
        ..color = (isDark ? const Color(0xFFFFFBEB) : Colors.white)
            .withValues(alpha: 0.90)
        ..style = PaintingStyle.fill;

      canvas.drawCircle(
        Offset(center.dx - radius * 0.32, center.dy - radius * 0.32),
        radius * 0.24,
        glintPaint,
      );

      // Bottom Inner Light Arc Reflection
      final arcPaint = Paint()
        ..color = (isDark ? Colors.amber.shade200 : Colors.white)
            .withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;

      final arcPath = Path()
        ..addArc(
          Rect.fromCircle(center: center, radius: radius * 0.74),
          math.pi * 0.15,
          math.pi * 0.70,
        );

      canvas.drawPath(arcPath, arcPaint);

      // Ambient Glint Starburst for select large droplets
      if (d.hasGlint) {
        final glintCenter = Offset(
          center.dx - radius * 0.32,
          center.dy - radius * 0.32,
        );
        _drawSunlightSparkle(canvas, glintCenter, radius * 0.5);
      }
    }
  }

  void _drawSunlightSparkle(Canvas canvas, Offset center, double size) {
    final sparklePaint = Paint()
      ..color = (isDark ? const Color(0xFFFEF3C7) : Colors.white)
          .withValues(alpha: 0.85)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(center.dx - size, center.dy),
      Offset(center.dx + size, center.dy),
      sparklePaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - size),
      Offset(center.dx, center.dy + size),
      sparklePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _WaterDropletsPainter oldDelegate) =>
      oldDelegate.timeProgress != timeProgress || oldDelegate.isDark != isDark;
}
