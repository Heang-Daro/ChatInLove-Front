import 'package:flutter/material.dart';

import '../../api/api.dart';
import '../../service/ProfileShareService.dart';
import '../SharedProfileScreen.dart';

class ProfileShareMessageCard extends StatelessWidget {
  final SharedProfileData data;
  final bool isMe;

  const ProfileShareMessageCard({
    super.key,
    required this.data,
    required this.isMe,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isMe
        ? Colors.white.withValues(alpha: 0.16)
        : (isDark ? Colors.black26 : Colors.white.withValues(alpha: 0.85));
    final titleColor =
        isMe ? Colors.white : (isDark ? Colors.white : Colors.black87);
    final subtitleColor = isMe
        ? Colors.white70
        : (isDark ? Colors.grey.shade300 : Colors.grey.shade700);
    final avatarUrl = data.avatarUrl != null && data.avatarUrl!.isNotEmpty
        ? resolveFileUrl(data.avatarUrl!)
        : null;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SharedProfileScreen(
              shareToken: data.shareToken.isNotEmpty
                  ? data.shareToken
                  : data.username,
              initialData: data,
            ),
          ),
        );
      },
      child: Container(
        width: 220,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isMe
                ? Colors.white24
                : Colors.pinkAccent.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: Colors.pinkAccent.withValues(alpha: 0.18),
              backgroundImage:
                  avatarUrl != null ? NetworkImage(avatarUrl) : null,
              child: avatarUrl == null
                  ? Text(
                      data.effectiveName.isNotEmpty
                          ? data.effectiveName[0].toUpperCase()
                          : 'U',
                      style: TextStyle(
                        color: isMe ? Colors.white : Colors.pinkAccent,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    data.effectiveName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: titleColor,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '@${data.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap to view profile',
                    style: TextStyle(
                      color: isMe ? Colors.white : Colors.pinkAccent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: subtitleColor,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
