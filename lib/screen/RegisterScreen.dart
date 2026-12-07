import 'package:flutter/material.dart';

import 'LoginScreen.dart';

class RegisterScreen extends StatelessWidget {
  final Function(ThemeMode) onThemeChanged;
  final ThemeMode currentThemeMode;

  const RegisterScreen({
    super.key,
    required this.onThemeChanged,
    required this.currentThemeMode,
  });

  @override
  Widget build(BuildContext context) {
    return LoginScreen(
      onThemeChanged: onThemeChanged,
      currentThemeMode: currentThemeMode,
      initialRegisterMode: true,
    );
  }
}
