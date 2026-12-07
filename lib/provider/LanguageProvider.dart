import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';

class LanguageProvider extends ChangeNotifier {
  static const String _storageKey = 'app_language_code';
  static const String _welcomeDoneKey = 'welcome_language_seen';

  String _languageCode = 'en';
  bool _initialized = false;
  bool _hasCompletedWelcome = false;

  LanguageProvider() {
    _loadSavedLanguage();
  }

  String get languageCode => _languageCode;
  bool get isInitialized => _initialized;
  bool get hasCompletedWelcome => _hasCompletedWelcome;
  Locale get locale => Locale(_languageCode);

  AppLanguageOption get currentLanguage => kSupportedAppLanguages.firstWhere(
        (lang) => lang.code == _languageCode,
        orElse: () => kSupportedAppLanguages.first,
      );

  String tr(String key) => AppStrings.translate(_languageCode, key);

  Future<void> _loadSavedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_storageKey);
      if (saved != null &&
          kSupportedAppLanguages.any((lang) => lang.code == saved)) {
        _languageCode = saved;
      }
      _hasCompletedWelcome = prefs.getBool(_welcomeDoneKey) ?? false;
    } catch (_) {}
    _initialized = true;
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    if (!kSupportedAppLanguages.any((lang) => lang.code == code)) return;
    if (_languageCode == code) return;
    _languageCode = code;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, code);
    } catch (_) {}
  }

  Future<void> completeWelcome() async {
    _hasCompletedWelcome = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_welcomeDoneKey, true);
    } catch (_) {}
  }

  void reopenWelcome() {
    if (!_hasCompletedWelcome) return;
    _hasCompletedWelcome = false;
    notifyListeners();
  }
}
