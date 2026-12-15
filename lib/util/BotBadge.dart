import 'package:flutter/material.dart';

import 'package:love_in_chat/api/api.dart';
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

class VerifiedBadge extends StatelessWidget {
  final double size;
  final bool onDarkBackground;

  const VerifiedBadge({
    super.key,
    this.size = 16,
    this.onDarkBackground = false,
  });

  @override
  Widget build(BuildContext context) {
    final badgeColor = onDarkBackground ? Colors.white : AppColors.primary;
    return Padding(
      padding: const EdgeInsets.only(left: 5),
      child: Tooltip(
        message: 'Verified',
        child: Icon(
          Icons.verified_rounded,
          size: size,
          color: badgeColor,
        ),
      ),
    );
  }
}

class BotAvatar extends StatelessWidget {
  final String? profileImageUrl;
  final double radius;

  const BotAvatar({
    super.key,
    this.profileImageUrl,
    this.radius = 24,
  });

  @override
  Widget build(BuildContext context) {
    final raw = profileImageUrl?.trim() ?? '';
    final resolved = raw.isNotEmpty ? resolveFileUrl(raw) : null;
    final diameter = radius * 2;

    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: const BoxDecoration(
        gradient: AppColors.brandGradient,
        shape: BoxShape.circle,
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: Colors.white,
        child: resolved != null
            ? ClipOval(
                child: Image.network(
                  resolved,
                  width: diameter,
                  height: diameter,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.smart_toy_rounded,
                    color: AppColors.primary,
                    size: radius + 2,
                  ),
                ),
              )
            : Icon(
                Icons.smart_toy_rounded,
                color: AppColors.primary,
                size: radius + 2,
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
