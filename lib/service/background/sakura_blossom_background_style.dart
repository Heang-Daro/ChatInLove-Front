import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Romantic Sakura Cherry Blossom Falling Petals Background.
class SakuraBlossomBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'sakura_blossom';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('sakura_blossom_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Romantic cherry blossom spring with floating falling petals';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFB0E0E6), Color(0xFFFFC0CB), Color(0xFFFFB6C1)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: _MiniSakuraPainter(),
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
                Icon(Icons.local_florist_rounded,
                    color: Color(0xFFFF4081), size: 12),
                SizedBox(width: 4),
                Text(
                  'Sakura',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFF4081),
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
    return const _SakuraBlossomBackgroundWidget();
  }
}

class _SakuraBlossomBackgroundWidget extends StatefulWidget {
  const _SakuraBlossomBackgroundWidget();

  @override
  State<_SakuraBlossomBackgroundWidget> createState() =>
      __SakuraBlossomBackgroundWidgetState();
}

class __SakuraBlossomBackgroundWidgetState
    extends State<_SakuraBlossomBackgroundWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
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
              ? const [Color(0xFF1F121C), Color(0xFF2A1523), Color(0xFF180B16)]
              : const [Color(0xFFBCE3F5), Color(0xFFFFD6E0), Color(0xFFFFC2D1)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            size: Size.infinite,
            painter: _SakuraPetalsPainter(
              progress: _controller.value,
              isDark: isDark,
            ),
          );
        },
      ),
    );
  }
}

class _MiniSakuraPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFFFF80AB).withValues(alpha: 0.85);

    _drawSakuraFlower(canvas, Offset(size.width * 0.25, size.height * 0.3), 6, 0.2, paint);
    _drawSakuraFlower(canvas, Offset(size.width * 0.75, size.height * 0.25), 8, 0.5, paint);
    _drawSakuraFlower(canvas, Offset(size.width * 0.65, size.height * 0.7), 7, 0.8, paint);
  }

  void _drawSakuraFlower(
      Canvas canvas, Offset center, double radius, double rotation, Paint paint) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);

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

    final centerPaint = Paint()
      ..color = const Color(0xFFFFD700).withValues(alpha: paint.color.a);
    canvas.drawCircle(Offset.zero, radius * 0.22, centerPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PetalData {
  final double x;
  final double speedY;
  final double radius;
  final double swaySpeed;
  final double rotationSpeed;
  final bool isFlower;

  const _PetalData({
    required this.x,
    required this.speedY,
    required this.radius,
    required this.swaySpeed,
    required this.rotationSpeed,
    required this.isFlower,
  });
}

class _SakuraPetalsPainter extends CustomPainter {
  final double progress;
  final bool isDark;

  _SakuraPetalsPainter({required this.progress, required this.isDark});

  static const List<_PetalData> _petals = [
    _PetalData(x: 0.15, speedY: 1.0, radius: 10, swaySpeed: 1.2, rotationSpeed: 1.5, isFlower: true),
    _PetalData(x: 0.35, speedY: 0.85, radius: 7, swaySpeed: 1.8, rotationSpeed: 2.1, isFlower: false),
    _PetalData(x: 0.65, speedY: 1.15, radius: 12, swaySpeed: 1.0, rotationSpeed: 1.1, isFlower: true),
    _PetalData(x: 0.85, speedY: 0.9, radius: 8, swaySpeed: 1.5, rotationSpeed: 1.8, isFlower: false),
    _PetalData(x: 0.48, speedY: 1.25, radius: 6, swaySpeed: 2.0, rotationSpeed: 2.4, isFlower: false),
    _PetalData(x: 0.25, speedY: 0.95, radius: 11, swaySpeed: 1.1, rotationSpeed: 1.3, isFlower: true),
    _PetalData(x: 0.75, speedY: 1.05, radius: 8, swaySpeed: 1.6, rotationSpeed: 1.9, isFlower: false),
    _PetalData(x: 0.92, speedY: 0.8, radius: 9, swaySpeed: 1.4, rotationSpeed: 1.6, isFlower: true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final Color pinkColor = isDark ? const Color(0xFFFF80AB) : const Color(0xFFFF4081);

    for (int i = 0; i < _petals.length; i++) {
      final p = _petals[i];
      final yProgress = (progress * p.speedY + i * 0.13) % 1.0;
      final y = yProgress * (size.height + 40) - 20;
      final x = size.width * p.x + math.sin((progress * p.swaySpeed + i) * math.pi * 2) * 22.0;
      final rotation = (progress * p.rotationSpeed + i) * math.pi * 2;
      final opacity = (0.35 + 0.5 * math.sin(yProgress * math.pi)).clamp(0.2, 0.9);

      final paint = Paint()..color = pinkColor.withValues(alpha: opacity);

      if (p.isFlower) {
        _drawSakuraFlower(canvas, Offset(x, y), p.radius, rotation, paint);
      } else {
        _drawSinglePetal(canvas, Offset(x, y), p.radius, rotation, paint);
      }
    }
  }

  void _drawSakuraFlower(
      Canvas canvas, Offset center, double radius, double rotation, Paint paint) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);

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

    final centerPaint = Paint()
      ..color = const Color(0xFFFFD700).withValues(alpha: paint.color.a);
    canvas.drawCircle(Offset.zero, radius * 0.22, centerPaint);

    canvas.restore();
  }

  void _drawSinglePetal(
      Canvas canvas, Offset center, double radius, double rotation, Paint paint) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);

    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(
          -radius * 0.5, -radius * 0.5, -radius * 0.6, -radius * 1.2, 0, -radius * 1.3)
      ..cubicTo(
          radius * 0.6, -radius * 1.2, radius * 0.5, -radius * 0.5, 0, 0);

    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SakuraPetalsPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}
