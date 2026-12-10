import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Liquid Gradient Aurora Waves Animated Background.
class AuroraWavesBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'aurora_waves';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('aurora_waves_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Smooth drifting liquid gradient aurora waves';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFFFE4EC), Color(0xFFDDF4FF), Color(0xFFF1E3FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: _MiniAuroraPainter(),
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
                Icon(Icons.waves_rounded, color: Colors.teal, size: 12),
                SizedBox(width: 4),
                Text(
                  'Aurora',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.teal,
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
    return const _AuroraWavesBackgroundWidget();
  }
}

class _AuroraWavesBackgroundWidget extends StatefulWidget {
  const _AuroraWavesBackgroundWidget();

  @override
  State<_AuroraWavesBackgroundWidget> createState() =>
      __AuroraWavesBackgroundWidgetState();
}

class __AuroraWavesBackgroundWidgetState
    extends State<_AuroraWavesBackgroundWidget>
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

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final waveOffset1 = math.sin(t * math.pi * 2);
        final waveOffset2 = math.cos(t * math.pi * 2);

        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(
                -0.8 + waveOffset1 * 0.3,
                -0.8 + waveOffset2 * 0.3,
              ),
              end: Alignment(
                0.8 - waveOffset2 * 0.3,
                0.8 - waveOffset1 * 0.3,
              ),
              colors: isDark
                  ? const [
                      Color(0xFF1B0F1A),
                      Color(0xFF0F1B2B),
                      Color(0xFF190F2C),
                    ]
                  : const [
                      Color(0xFFFFF0F5),
                      Color(0xFFE0F2FE),
                      Color(0xFFF3E8FF),
                    ],
            ),
          ),
          child: CustomPaint(
            size: Size.infinite,
            painter: _AuroraWavesPainter(progress: t, isDark: isDark),
          ),
        );
      },
    );
  }
}

class _MiniAuroraPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint1 = Paint()
      ..color = Colors.pinkAccent.withValues(alpha: 0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 15);
    final paint2 = Paint()
      ..color = Colors.lightBlueAccent.withValues(alpha: 0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 15);

    canvas.drawCircle(Offset(size.width * 0.3, size.height * 0.3), 20, paint1);
    canvas.drawCircle(Offset(size.width * 0.7, size.height * 0.7), 22, paint2);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AuroraWavesPainter extends CustomPainter {
  final double progress;
  final bool isDark;

  _AuroraWavesPainter({required this.progress, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final double phase = progress * math.pi * 2;

    // Orb 1: Soft Pink / Rose Glow
    final p1 = Paint()
      ..color = (isDark ? Colors.pinkAccent : const Color(0xFFFF80AB))
          .withValues(alpha: isDark ? 0.22 : 0.28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60);
    canvas.drawCircle(
      Offset(
        size.width * (0.3 + math.sin(phase) * 0.15),
        size.height * (0.35 + math.cos(phase) * 0.12),
      ),
      110,
      p1,
    );

    // Orb 2: Soft Sky Blue / Cyan Glow
    final p2 = Paint()
      ..color = (isDark ? Colors.cyanAccent : const Color(0xFF80D8FF))
          .withValues(alpha: isDark ? 0.18 : 0.24)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 70);
    canvas.drawCircle(
      Offset(
        size.width * (0.75 + math.cos(phase) * 0.15),
        size.height * (0.65 + math.sin(phase) * 0.15),
      ),
      120,
      p2,
    );

    // Orb 3: Lavender / Purple Soft Shimmer
    final p3 = Paint()
      ..color = (isDark ? Colors.purpleAccent : const Color(0xFFE040FB))
          .withValues(alpha: isDark ? 0.16 : 0.20)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 65);
    canvas.drawCircle(
      Offset(
        size.width * (0.45 + math.sin(phase + math.pi) * 0.18),
        size.height * (0.8 + math.cos(phase + math.pi) * 0.10),
      ),
      100,
      p3,
    );
  }

  @override
  bool shouldRepaint(covariant _AuroraWavesPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}
