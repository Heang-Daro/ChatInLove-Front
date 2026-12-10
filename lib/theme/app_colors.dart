import 'package:flutter/material.dart';

/// Centralized color palette for Love_In_Chat UI/UX Design System.
abstract class AppColors {
  // Brand Colors
  static const Color primary = Color(0xFFFF2A7A); // Romantic Pink Accent
  static const Color primaryVariant = Color(0xFFD8005A);
  static const Color secondary = Color(0xFF9E00FF); // Purple Accent
  static const Color accent = Color(0xFFFF5252);

  // Gradient Colors
  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFFFF007A), Color(0xFF9E00FF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient callButtonGradient = LinearGradient(
    colors: [Color(0xFFFF2A7A), Color(0xFFFF5252)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Light Theme Colors
  static const Color lightBackground = Color(0xFFF9FAFB);
  static const Color lightSurface = Colors.white;
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightTextPrimary = Color(0xFF111827);
  static const Color lightTextSecondary = Color(0xFF6B7280);
  static const Color lightBorder = Color(0xFFE5E7EB);

  // Dark Theme Colors
  static const Color darkBackground = Color(0xFF0F0B10);
  static const Color darkSurface = Color(0xFF19131D);
  static const Color darkCard = Color(0xFF221A28);
  static const Color darkTextPrimary = Color(0xFFF9FAFB);
  static const Color darkTextSecondary = Color(0xFF9CA3AF);
  static const Color darkBorder = Color(0xFF32273B);

  // Status & Indication Colors
  static const Color onlineGreen = Color(0xFF10B981);
  static const Color offlineGrey = Color(0xFF9CA3AF);
  static const Color errorRed = Color(0xFFEF4444);
  static const Color warningAmber = Color(0xFFF59E0B);
  static const Color infoBlue = Color(0xFF3B82F6);

  // Message Bubbles
  static const Color bubbleSent = Color(0xFFFF2A7A);
  static const Color bubbleReceivedLight = Color(0xFFF3F4F6);
  static const Color bubbleReceivedDark = Color(0xFF2A2033);
}
