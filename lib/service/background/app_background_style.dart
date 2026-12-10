import 'package:flutter/material.dart';

/// Abstract Strategy Contract for App & Chat List Background Styles.
abstract class AppBackgroundStyle {
  String get id;
  String title(BuildContext context);
  String subtitle(BuildContext context);
  Widget buildThumbnail(BuildContext context);
  Widget buildBackgroundLayer(BuildContext context, {Color? customColor});
  bool get requiresColorPicker => false;
}
