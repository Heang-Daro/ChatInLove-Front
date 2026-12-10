import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Blossom Meadow Pure Static HD Scenery Image Background (No Animation).
class BlossomMeadowBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'blossom_meadow';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('blossom_meadow_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'HD blossom mountain valley original wallpaper scenery';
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
            child: _buildMeadowImage(isDark: isDark),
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
                Icon(Icons.image_rounded, color: Colors.pinkAccent, size: 12),
                SizedBox(width: 4),
                Text(
                  'Scenery',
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
        // ── 1. Pure High-Definition Original Scenery Image ─────────────────
        Positioned.fill(
          child: _buildMeadowImage(isDark: isDark),
        ),

        // ── 2. Subtle Readability Tint Overlay ─────────────────────────────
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

  static Widget _buildMeadowImage({required bool isDark}) {
    return Image.asset(
      'assets/background/blossom_meadow.png',
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (context, error, stackTrace) {
        return Image.network(
          'https://images.unsplash.com/photo-1522383225653-ed111181a951?q=80&w=1200&auto=format&fit=crop',
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (context, error, stackTrace) => Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? const [Color(0xFF141226), Color(0xFF261225), Color(0xFF38152D)]
                    : const [Color(0xFF7BC5F7), Color(0xFFF8BBD0), Color(0xFFFF80AB)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        );
      },
    );
  }
}
