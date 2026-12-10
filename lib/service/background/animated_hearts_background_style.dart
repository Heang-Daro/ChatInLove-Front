import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import '../../util/WelcomeBackground.dart';
import '../../widget/background/thumbnail_hearts_painter.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Animated Hearts Background Style.
class AnimatedHeartsBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'animated_hearts';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('animated_love_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Soft ambient glowing orbs & floating hearts';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFFFF0F5), Color(0xFFFFD8E7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: ThumbnailHeartsPainter(),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.favorite, color: Colors.pinkAccent, size: 12),
                SizedBox(width: 4),
                Text(
                  'Love',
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
    return const WelcomeBackground(child: SizedBox.expand());
  }
}
