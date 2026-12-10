import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Sakura Valley Wallpaper Background.
class SakuraValleyBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'sakura_valley';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('sakura_valley_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Dreamy sakura mountain valley under pink sunset clouds';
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
            child: _buildValleyImage(isDark: isDark),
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
                Icon(Icons.landscape_rounded, color: Colors.pinkAccent, size: 12),
                SizedBox(width: 4),
                Text(
                  'Valley',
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
          child: _buildValleyImage(isDark: isDark),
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

  static Widget _buildValleyImage({required bool isDark}) {
    return Image.network(
      'https://images.unsplash.com/photo-1522383225653-ed111181a951?q=80&w=1200&auto=format&fit=crop',
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (context, error, stackTrace) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? const [Color(0xFF1B0E1E), Color(0xFF281129), Color(0xFF150917)]
                : const [Color(0xFF87CEEB), Color(0xFFF8BBD0), Color(0xFFFF80AB)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
      ),
    );
  }
}
