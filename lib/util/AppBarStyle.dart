import 'dart:ui';
import 'package:flutter/material.dart';
import '../service/ChatAppearanceService.dart';

/// The look of every app bar across the app.
/// Features a translucent Frosted Glass Skin effect with [BackdropFilter] and dynamic theme colors.
class AppBarStyle {
  const AppBarStyle._();

  static AppBar build({
    required String title,
    Widget? leading,
    List<Widget>? actions,
    PreferredSizeWidget? bottom,
    bool centerTitle = false,
  }) {
    final activeAppBarColor = ChatAppearanceService.appBarColor.value;
    final isDarkBar =
        ThemeData.estimateBrightnessForColor(activeAppBarColor) ==
            Brightness.dark;
    final fgColor = isDarkBar ? Colors.white : Colors.black87;

    return AppBar(
      backgroundColor: activeAppBarColor.withValues(
        alpha: isDarkBar ? 0.72 : 0.78,
      ),
      foregroundColor: fgColor,
      elevation: 0,
      shadowColor: Colors.transparent,
      flexibleSpace: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            color: activeAppBarColor.withValues(
              alpha: isDarkBar ? 0.72 : 0.78,
            ),
          ),
        ),
      ),
      shape: Border(
        bottom: BorderSide(
          width: 1.2,
          color: Colors.white.withValues(alpha: isDarkBar ? 0.35 : 0.52),
        ),
      ),
      iconTheme: IconThemeData(color: fgColor),
      actionsIconTheme: IconThemeData(color: fgColor),
      titleSpacing: 16,
      centerTitle: centerTitle,
      title: Text(
        title,
        style: TextStyle(
          color: fgColor,
          fontFamily: 'Montserrat',
          fontSize: 21,
          fontWeight: FontWeight.bold,
          height: 1.35,
          shadows: const [
            Shadow(
              offset: Offset(0, 1),
              blurRadius: 3.0,
              color: Color(0x33000000),
            ),
          ],
        ),
      ),
      leading: leading,
      actions: actions,
      bottom: bottom,
    );
  }
}
