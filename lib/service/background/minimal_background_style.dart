import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Minimal Solid Surface Style.
class MinimalBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'minimal';

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('minimal_solid_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Clean, solid minimal surface background';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF4F5F7),
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            height: 10,
            decoration: BoxDecoration(
              color: isDark ? Colors.white24 : Colors.grey.shade300,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            height: 10,
            width: 42,
            decoration: BoxDecoration(
              color: isDark ? Colors.white12 : Colors.grey.shade200,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget buildBackgroundLayer(BuildContext context, {Color? customColor}) {
    final colors = Theme.of(context).colorScheme;
    return Container(color: colors.surface);
  }
}
