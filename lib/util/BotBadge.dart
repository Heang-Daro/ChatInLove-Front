import 'package:flutter/material.dart';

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
