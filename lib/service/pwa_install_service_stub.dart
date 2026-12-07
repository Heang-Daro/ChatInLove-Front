class PwaInstallService {
  static bool get isStandalone => true;
  static bool get canNativeInstall => false;
  static String get platform => 'mobile';

  static Future<bool> promptNativeInstall() async => false;
}
