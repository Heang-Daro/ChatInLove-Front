import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

import 'ProfileShareService.dart';

class DeepLinkService extends ChangeNotifier {
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _sub;

  String? _activeGuestShareToken;
  String? _pendingRedirectShareToken;
  String? _pendingAuthenticatedShareToken;

  String? get activeGuestShareToken => _activeGuestShareToken;
  String? get pendingRedirectShareToken => _pendingRedirectShareToken;
  String? get pendingAuthenticatedShareToken => _pendingAuthenticatedShareToken;

  Future<void> initialize() async {
    if (kIsWeb) {
      _handleUri(Uri.base);
      return;
    }

    try {
      final initial = await _appLinks.getInitialLink();
      if (initial != null) {
        _handleUri(initial);
      }
    } catch (_) {}

    _sub?.cancel();
    _sub = _appLinks.uriLinkStream.listen(_handleUri, onError: (_) {});
  }

  void _handleUri(Uri uri) {
    final token = ProfileShareService.extractShareTokenFromUri(uri);
    if (token == null || token.isEmpty) return;
    _activeGuestShareToken = token;
    _pendingAuthenticatedShareToken = token;
    notifyListeners();
  }

  void requestLoginForProfile(String token) {
    _pendingRedirectShareToken = token;
    _activeGuestShareToken = null;
    notifyListeners();
  }

  void dismissGuestProfile() {
    if (_activeGuestShareToken == null) return;
    _activeGuestShareToken = null;
    notifyListeners();
  }

  String? consumePendingRedirectShareToken() {
    final token = _pendingRedirectShareToken;
    _pendingRedirectShareToken = null;
    return token;
  }

  String? consumePendingAuthenticatedShareToken() {
    final token = _pendingAuthenticatedShareToken;
    _pendingAuthenticatedShareToken = null;
    return token;
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
