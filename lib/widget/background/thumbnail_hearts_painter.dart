import 'package:flutter/material.dart';

/// CustomPainter for rendering mini ambient floating heart particles.
class ThumbnailHeartsPainter extends CustomPainter {
  final bool isDark;

  ThumbnailHeartsPainter({this.isDark = false});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.pink.shade300 : Colors.pinkAccent)
          .withValues(alpha: 0.35);

    _drawHeart(canvas, Offset(size.width * 0.22, size.height * 0.3), 6, paint);
    _drawHeart(canvas, Offset(size.width * 0.78, size.height * 0.25), 8, paint);
    _drawHeart(canvas, Offset(size.width * 0.75, size.height * 0.75), 5, paint);
    _drawHeart(canvas, Offset(size.width * 0.25, size.height * 0.8), 7, paint);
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
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
