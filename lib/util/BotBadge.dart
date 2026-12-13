import 'package:flutter/material.dart';

import 'package:love_in_chat/theme/app_colors.dart';

/// Returns true for official In Love system accounts (`@in_love`, `@system_bot`).
bool isOfficialSystemAccount(
  String? username, {
  String? displayName,
  bool isBot = false,
}) {
  final u = (username ?? '').trim().toLowerCase();
  if (u == 'in_love' || u == 'in love' || u == 'system_bot') {
    return true;
  }
  if (isBot) {
    final d = (displayName ?? '').trim().toLowerCase();
    return d == 'in love' || d == 'in_love';
  }
  return false;
}

class OfficialVerifiedBadge extends StatelessWidget {
  final double size;
  final bool onDarkBackground;

  const OfficialVerifiedBadge({
    super.key,
    this.size = 16,
    this.onDarkBackground = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 5),
      child: Tooltip(
        message: 'Official In Love',
        child: Icon(
          Icons.verified_rounded,
          size: size,
          color: onDarkBackground ? Colors.white : AppColors.primary,
        ),
      ),
    );
  }
}

class BotBadge extends StatelessWidget {
  final double fontSize;

  const BotBadge({super.key, this.fontSize = 10});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.pinkAccent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: Colors.pinkAccent.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Text(
        'BOT',
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          color: Colors.pinkAccent,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
