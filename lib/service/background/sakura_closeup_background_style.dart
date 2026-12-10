import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Close-up Pastel Sakura Bloom Wallpaper Background.
class SakuraCloseUpBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'sakura_closeup';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('sakura_closeup_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Soft pastel close-up cherry blossoms & bokeh';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: _buildCloseUpImage(isDark: isDark),
          ),
          Positioned.fill(
            child: Container(
              color: (isDark ? Colors.black : Colors.white)
                  .withValues(alpha: isDark ? 0.25 : 0.08),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: (isDark ? Colors.black : Colors.white)
                  .withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: Colors.pinkAccent.withValues(alpha: 0.4),
              ),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.local_florist_rounded, color: Colors.pinkAccent, size: 12),
                SizedBox(width: 4),
                Text(
                  'Bloom',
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      children: [
        Positioned.fill(
          child: _buildCloseUpImage(isDark: isDark),
        ),
        Positioned.fill(
          child: Container(
            color: isDark
                ? Colors.black.withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
      ],
    );
  }

  static Widget _buildCloseUpImage({required bool isDark}) {
    return Image.network(
      'https://images.unsplash.com/photo-1518895949257-7621c3c786d7?q=80&w=1200&auto=format&fit=crop',
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (context, error, stackTrace) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? const [Color(0xFF23101E), Color(0xFF1D0B19), Color(0xFF140812)]
                : const [Color(0xFFFFF0F5), Color(0xFFFFD6E0), Color(0xFFFFB6C1)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
      ),
    );
  }
}
