import 'package:flutter/material.dart';
import '../service/ChatAppearanceService.dart';

/// The look of every app bar across the app.
/// Dynamically updates with [ChatAppearanceService.appBarColor] for custom theme chrome customization.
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
      backgroundColor: activeAppBarColor.withValues(alpha: 0.92),
      foregroundColor: fgColor,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: Border(
        bottom: BorderSide(
          width: 1.5,
          color: activeAppBarColor,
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
          shadows: isDarkBar
              ? const [
                  Shadow(
                    offset: Offset(1.0, 1.0),
                    blurRadius: 3.0,
                    color: Color(0x4D000000),
                  ),
                ]
              : null,
        ),
      ),
      leading: leading,
      actions: actions,
      bottom: bottom,
    );
  }
}
