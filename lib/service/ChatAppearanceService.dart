import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shared, persisted appearance choices for conversations, chrome colors, background styles, and 3D glass water droplet overlay.
class ChatAppearanceService {
  ChatAppearanceService._();

  static const _preferenceKey = 'conversation_background_color';
  static const _stylePreferenceKey = 'home_background_style';
  static const _appBarColorKey = 'chrome_app_bar_color';
  static const _bottomBarColorKey = 'chrome_bottom_bar_color';
  static const _iconColorKey = 'chrome_icon_color';
  static const _waterDropletOverlayKey = 'water_droplet_overlay_enabled';

  static const Color defaultPink = Color(0xFFFF4D8D);
  static const Color defaultBackground = Color(0xFFFFF7FA);

  static final ValueNotifier<Color> backgroundColor =
      ValueNotifier<Color>(defaultBackground);

  /// Options: 'animated_hearts', 'sakura_valley', 'sakura_lake', 'sakura_closeup',
  /// 'blossom_meadow', 'sakura_tree_petals', 'sakura_blossom', 'starry_night',
  /// 'bubble_float', 'aurora_waves', 'minimal', 'custom_color'
  static final ValueNotifier<String> homeBackgroundStyle =
      ValueNotifier<String>('animated_hearts');

  // 3D Glass Water Droplets Overlay Notifier
  static final ValueNotifier<bool> isWaterDropletEnabled =
      ValueNotifier<bool>(false);

  // Chrome Color Customization Notifiers
  static final ValueNotifier<Color> appBarColor =
      ValueNotifier<Color>(defaultPink);
  static final ValueNotifier<Color> bottomBarColor =
      ValueNotifier<Color>(defaultPink);
  static final ValueNotifier<Color> iconColor =
      ValueNotifier<Color>(defaultPink);

  static const List<Color> availableColors = [
    Color(0xFFFF4D8D), // Signature In Love Pink
    Color(0xFFE91E63), // Rose Pink
    Color(0xFF9C27B0), // Purple
    Color(0xFF673AB7), // Deep Purple
    Color(0xFF3F51B5), // Indigo
    Color(0xFF2196F3), // Blue
    Color(0xFF00BCD4), // Cyan
    Color(0xFF009688), // Teal
    Color(0xFF4CAF50), // Green
    Color(0xFFFF9800), // Orange
    Color(0xFF607D8B), // Slate Blue
    Color(0xFF202127), // Dark Slate
  ];

  static Future<void> initialize() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedColor = preferences.getInt(_preferenceKey);
      if (savedColor != null) {
        backgroundColor.value = Color(savedColor);
      }
      final savedStyle = preferences.getString(_stylePreferenceKey);
      if (savedStyle != null && savedStyle.isNotEmpty) {
        homeBackgroundStyle.value = savedStyle;
      }
      final savedDroplets = preferences.getBool(_waterDropletOverlayKey);
      if (savedDroplets != null) {
        isWaterDropletEnabled.value = savedDroplets;
      }
      final savedAppBarColor = preferences.getInt(_appBarColorKey);
      if (savedAppBarColor != null) {
        appBarColor.value = Color(savedAppBarColor);
      }
      final savedBottomBarColor = preferences.getInt(_bottomBarColorKey);
      if (savedBottomBarColor != null) {
        bottomBarColor.value = Color(savedBottomBarColor);
      }
      final savedIconColor = preferences.getInt(_iconColorKey);
      if (savedIconColor != null) {
        iconColor.value = Color(savedIconColor);
      }
    } catch (error) {
      debugPrint('ChatAppearanceService: could not load preference: $error');
    }
  }

  static Future<void> setBackgroundColor(Color color) async {
    backgroundColor.value = color;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt(_preferenceKey, color.toARGB32());
    } catch (error) {
      debugPrint('ChatAppearanceService: could not save preference: $error');
    }
  }

  static Future<void> setHomeBackgroundStyle(String style) async {
    homeBackgroundStyle.value = style;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_stylePreferenceKey, style);
    } catch (error) {
      debugPrint(
        'ChatAppearanceService: could not save style preference: $error',
      );
    }
  }

  static Future<void> toggleWaterDroplet(bool value) async {
    isWaterDropletEnabled.value = value;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_waterDropletOverlayKey, value);
    } catch (error) {
      debugPrint(
        'ChatAppearanceService: could not save waterDropletOverlay: $error',
      );
    }
  }

  static Future<void> setAppBarColor(Color color) async {
    appBarColor.value = color;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt(_appBarColorKey, color.toARGB32());
    } catch (error) {
      debugPrint('ChatAppearanceService: could not save appBarColor: $error');
    }
  }

  static Future<void> setBottomBarColor(Color color) async {
    bottomBarColor.value = color;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt(_bottomBarColorKey, color.toARGB32());
    } catch (error) {
      debugPrint(
        'ChatAppearanceService: could not save bottomBarColor: $error',
      );
    }
  }

  static Future<void> setIconColor(Color color) async {
    iconColor.value = color;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt(_iconColorKey, color.toARGB32());
    } catch (error) {
      debugPrint('ChatAppearanceService: could not save iconColor: $error');
    }
  }

  static Future<void> setChromeColor(Color color) async {
    await Future.wait([
      setAppBarColor(color),
      setBottomBarColor(color),
      setIconColor(color),
    ]);
  }

  static Future<void> resetChromeColorsToDefault() async {
    appBarColor.value = defaultPink;
    bottomBarColor.value = defaultPink;
    iconColor.value = defaultPink;
    isWaterDropletEnabled.value = false;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(_appBarColorKey);
      await preferences.remove(_bottomBarColorKey);
      await preferences.remove(_iconColorKey);
      await preferences.remove(_waterDropletOverlayKey);
    } catch (error) {
      debugPrint('ChatAppearanceService: could not reset chrome colors: $error');
    }
  }
}
