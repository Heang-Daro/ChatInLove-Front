import 'dart:js_interop';

@JS('__isPwaStandalone')
external bool _jsIsPwaStandalone();

@JS('__canNativeInstallPwa')
external bool _jsCanNativeInstallPwa();

@JS('__getPwaPlatform')
external String _jsGetPwaPlatform();

@JS('__promptInstallPwa')
external JSPromise<JSBoolean> _jsPromptInstallPwa();

class PwaInstallService {
  static bool get isStandalone {
    try {
      return _jsIsPwaStandalone();
    } catch (_) {
      return false;
    }
  }

  static bool get canNativeInstall {
    try {
      return _jsCanNativeInstallPwa();
    } catch (_) {
      return false;
    }
  }

  static String get platform {
    try {
      return _jsGetPwaPlatform();
    } catch (_) {
      return 'desktop';
    }
  }

  static Future<bool> promptNativeInstall() async {
    try {
      final result = await _jsPromptInstallPwa().toDart;
      return result.toDart;
    } catch (_) {
      return false;
    }
  }
}
