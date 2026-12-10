import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Romantic Starry Night Animated Background.
class StarryNightBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'starry_night';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('starry_night_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Deep romantic night sky with twinkling sparkling stars';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0C081D), Color(0xFF1B1233), Color(0xFF2D1330)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: _MiniStarsPainter(),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: Colors.amberAccent.withValues(alpha: 0.4),
              ),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome_rounded,
                    color: Colors.amberAccent, size: 12),
                SizedBox(width: 4),
                Text(
                  'Stars',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.amberAccent,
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
    return const _StarryNightBackgroundWidget();
  }
}

class _StarryNightBackgroundWidget extends StatefulWidget {
  const _StarryNightBackgroundWidget();

  @override
  State<_StarryNightBackgroundWidget> createState() =>
      __StarryNightBackgroundWidgetState();
}

class __StarryNightBackgroundWidgetState
    extends State<_StarryNightBackgroundWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0A0718), Color(0xFF18102E), Color(0xFF2A102D)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            size: Size.infinite,
            painter: _StarryNightPainter(progress: _controller.value),
          );
        },
      ),
    );
  }
}

class _MiniStarsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.amberAccent.withValues(alpha: 0.7);
    final starPaint = Paint()..color = Colors.white.withValues(alpha: 0.8);

    canvas.drawCircle(Offset(size.width * 0.2, size.height * 0.25), 1.5, starPaint);
    canvas.drawCircle(Offset(size.width * 0.8, size.height * 0.2), 2.0, paint);
    canvas.drawCircle(Offset(size.width * 0.7, size.height * 0.7), 1.5, starPaint);
    canvas.drawCircle(Offset(size.width * 0.3, size.height * 0.75), 2.2, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _StarryNightPainter extends CustomPainter {
  final double progress;

  _StarryNightPainter({required this.progress});

  static const List<({double x, double y, double size, double phaseOffset})>
      _stars = [
    (x: 0.12, y: 0.15, size: 2.2, phaseOffset: 0.0),
    (x: 0.82, y: 0.12, size: 3.0, phaseOffset: 0.35),
    (x: 0.45, y: 0.22, size: 1.8, phaseOffset: 0.7),
    (x: 0.28, y: 0.48, size: 2.5, phaseOffset: 0.15),
    (x: 0.88, y: 0.42, size: 2.0, phaseOffset: 0.5),
    (x: 0.65, y: 0.62, size: 3.2, phaseOffset: 0.8),
    (x: 0.18, y: 0.78, size: 2.1, phaseOffset: 0.25),
    (x: 0.76, y: 0.82, size: 2.8, phaseOffset: 0.6),
    (x: 0.50, y: 0.88, size: 1.6, phaseOffset: 0.9),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    for (int i = 0; i < _stars.length; i++) {
      final s = _stars[i];
      final twinkle =
          math.sin((progress + s.phaseOffset) * math.pi * 2) * 0.5 + 0.5;
      final opacity = (0.25 + twinkle * 0.75).clamp(0.1, 1.0);

      final paint = Paint()
        ..color = (i % 2 == 0 ? Colors.amberAccent : Colors.white)
            .withValues(alpha: opacity);

      final Offset center = Offset(size.width * s.x, size.height * s.y);
      canvas.drawCircle(center, s.size * (0.8 + twinkle * 0.4), paint);

      if (twinkle > 0.6) {
        final glowPaint = Paint()
          ..color = Colors.amberAccent.withValues(alpha: opacity * 0.3)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
        canvas.drawCircle(center, s.size * 2.5, glowPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StarryNightPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
