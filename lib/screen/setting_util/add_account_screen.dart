import 'package:flutter/material.dart';
import 'package:love_in_chat/screen/LoginScreen.dart';

/// Reuses [LoginScreen] with `isAddingAccount: true` as required by Single Entry Point (DRY Principle).
class AddAccountScreen extends StatelessWidget {
  const AddAccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return LoginScreen(
      onThemeChanged: (_) {},
      currentThemeMode: Theme.of(context).brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      isAddingAccount: true,
    );
  }
}
