import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../provider/LanguageProvider.dart';
import '../service/ChatAppearanceService.dart';

/// Frosted Liquid Glassmorphism "Create New Group" Button.
/// Blurs underlying background with backdrop filter, specular glowing rim,
/// and primary In Love rose accent tint.
class GlassCreateGroupButton extends StatelessWidget {
  final VoidCallback onPressed;

  const GlassCreateGroupButton({
    super.key,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<Color>(
      valueListenable: ChatAppearanceService.bottomBarColor,
      builder: (context, accentColor, _) {
        final isDarkAccent =
            ThemeData.estimateBrightnessForColor(accentColor) ==
                Brightness.dark;
        final fgColor = isDarkAccent ? Colors.white : Colors.black87;

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: accentColor.withValues(alpha: isDark ? 0.42 : 0.32),
                blurRadius: 16,
                spreadRadius: 1,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      accentColor.withValues(alpha: isDark ? 0.85 : 0.90),
                      accentColor.withValues(alpha: isDark ? 0.68 : 0.75),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: (isDarkAccent ? Colors.white : Colors.black)
                        .withValues(alpha: isDark ? 0.30 : 0.28),
                    width: 1.2,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: onPressed,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: fgColor.withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.group_add_rounded,
                              color: fgColor,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            lang.tr('new_group'),
                            style: TextStyle(
                              color: fgColor,
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.3,
                              height: 1.35,
                              shadows: isDarkAccent
                                  ? const [
                                      Shadow(
                                        offset: Offset(0, 1),
                                        blurRadius: 3,
                                        color: Color(0x33000000),
                                      ),
                                    ]
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
