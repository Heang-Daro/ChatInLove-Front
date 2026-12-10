import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Pastel Floating Bubbles Animated Background.
class BubbleFloatBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'bubble_float';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('bubble_float_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Floating pastel glowing bubbles & soft bokehs';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFFFF2F6), Color(0xFFEBEFFB), Color(0xFFF5E8FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: _MiniBubblesPainter(),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.bubble_chart_rounded,
                    color: Colors.purpleAccent, size: 12),
                SizedBox(width: 4),
                Text(
                  'Bubbles',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.purpleAccent,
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
    return const _BubbleFloatBackgroundWidget();
  }
}

class _BubbleFloatBackgroundWidget extends StatefulWidget {
  const _BubbleFloatBackgroundWidget();

  @override
  State<_BubbleFloatBackgroundWidget> createState() =>
      __BubbleFloatBackgroundWidgetState();
}

class __BubbleFloatBackgroundWidgetState
    extends State<_BubbleFloatBackgroundWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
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

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? const [Color(0xFF191322), Color(0xFF151828), Color(0xFF221123)]
              : const [Color(0xFFFFF4F8), Color(0xFFEEF2FF), Color(0xFFF8EEFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            size: Size.infinite,
            painter: _BubbleFloatPainter(
              progress: _controller.value,
              isDark: isDark,
            ),
          );
        },
      ),
    );
  }
}

class _MiniBubblesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.purpleAccent.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawCircle(Offset(size.width * 0.25, size.height * 0.35), 10, paint);
    canvas.drawCircle(Offset(size.width * 0.75, size.height * 0.25), 14, paint);
    canvas.drawCircle(Offset(size.width * 0.65, size.height * 0.75), 12, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BubbleFloatPainter extends CustomPainter {
  final double progress;
  final bool isDark;

  _BubbleFloatPainter({required this.progress, required this.isDark});

  static const List<
          ({double x, double y, double radius, Color lightColor, Color darkColor})>
      _bubbles = [
    (
      x: 0.18,
      y: 0.25,
      radius: 28,
      lightColor: Color(0xFFFF80AB),
      darkColor: Color(0xFFD81B60)
    ),
    (
      x: 0.82,
      y: 0.20,
      radius: 36,
      lightColor: Color(0xFF82B1FF),
      darkColor: Color(0xFF2979FF)
    ),
    (
      x: 0.72,
      y: 0.65,
      radius: 32,
      lightColor: Color(0xFFE040FB),
      darkColor: Color(0xFFAA00FF)
    ),
    (
      x: 0.22,
      y: 0.72,
      radius: 24,
      lightColor: Color(0xFFFF80AB),
      darkColor: Color(0xFFC2185B)
    ),
    (
      x: 0.50,
      y: 0.42,
      radius: 40,
      lightColor: Color(0xFFB388FF),
      darkColor: Color(0xFF651FFF)
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    for (int i = 0; i < _bubbles.length; i++) {
      final b = _bubbles[i];
      final floatOffset =
          math.sin((progress + i * 0.2) * math.pi * 2) * 16.0;
      final sideDrift = math.cos((progress + i * 0.2) * math.pi * 2) * 6.0;

      final center = Offset(
        size.width * b.x + sideDrift,
        size.height * b.y + floatOffset,
      );

      final Color baseColor = isDark ? b.darkColor : b.lightColor;

      // Soft glow fill
      final fillPaint = Paint()
        ..color = baseColor.withValues(alpha: isDark ? 0.15 : 0.18)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, b.radius, fillPaint);

      // Translucent bubble rim
      final strokePaint = Paint()
        ..color = baseColor.withValues(alpha: isDark ? 0.35 : 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8;
      canvas.drawCircle(center, b.radius, strokePaint);

      // Inner highlight spec
      final highlightPaint = Paint()
        ..color = Colors.white.withValues(alpha: isDark ? 0.25 : 0.5)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(
        Offset(center.dx - b.radius * 0.3, center.dy - b.radius * 0.3),
        b.radius * 0.22,
        highlightPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BubbleFloatPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}
