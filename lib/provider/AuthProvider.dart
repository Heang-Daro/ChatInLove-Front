import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Request/LoginRequest.dart';
import 'package:love_in_chat/model/Request/RegisterRequest.dart';
import 'package:love_in_chat/model/Response/AuthResponse.dart';
import '../model/Response/UserResponse.dart';
import '../service/AccountManager.dart';
import '../service/CacheService.dart';
import 'package:love_in_chat/service/E2eeService.dart';
import '../service/CallDeviceIdentity.dart';
import '../service/CallKitService.dart';
import '../service/CallRegistry.dart';
import '../service/DeviceLocationService.dart';
import '../service/PresenceService.dart';

typedef ConversationProviderResetter = void Function();

class SavedAccountLoginResult {
  final bool success;
  final String? emailOrUsername;
  final String? error;

  SavedAccountLoginResult({
    required this.success,
    this.emailOrUsername,
    this.error,
  });
}

class AuthProvider extends ChangeNotifier {
  final String baseUrl = "${REST_URL}/api/auth";
  UserResponse? _currentUser;
  UserResponse? get currentUser => _currentUser;

  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';
  static const _timeout = Duration(seconds: 15);
  String? _accessToken;
  String? _refreshToken;
  String? get currentRefreshToken => _refreshToken;
  bool _isLoading = false;
  bool _isInitialized = false;
  bool _tokenRefreshBound = false;
  static bool _googleSignInInitialized = false;
  static Future<void>? _googleInitFuture;
  bool _needsUsernameSetup = false;
  bool _googleTokenExchangeInFlight = false;
  String? _errorMessage;
  Completer<bool>? _refreshing;
  DateTime? _authCooldownUntil;
  Timer? _authCooldownTimer;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _googleAuthEventsSub;

  List<SavedAccount> _savedAccounts = [];
  List<SavedAccount> get savedAccounts => List.unmodifiable(_savedAccounts);

  String? get accessToken => _accessToken;
  bool get isLoading => _isLoading;
  bool get isInitialized => _isInitialized;
  bool get needsUsernameSetup => _needsUsernameSetup;
  String? get errorMessage => _errorMessage;
  bool get isAuthenticated => _accessToken != null;

  int get authCooldownRemainingSeconds {
    final until = _authCooldownUntil;
    if (until == null) return 0;
    final diff = until.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  bool get isInAuthCooldown => authCooldownRemainingSeconds > 0;

  void _startAuthCooldown(int seconds) {
    final clamped = seconds.clamp(1, 900);
    _authCooldownUntil = DateTime.now().add(Duration(seconds: clamped));
    _authCooldownTimer?.cancel();
    _authCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (authCooldownRemainingSeconds <= 0) {
        _authCooldownUntil = null;
        timer.cancel();
      }
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _authCooldownTimer?.cancel();
    unawaited(_googleAuthEventsSub?.cancel());
    super.dispose();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  void clearNeedsUsernameSetup() {
    if (!_needsUsernameSetup) return;
    _needsUsernameSetup = false;
    notifyListeners();
  }

  final Set<String> _blockedUserIds = {};
  Set<String> get blockedUserIds => Set.unmodifiable(_blockedUserIds);

  Future<bool> blockUser(String targetUserId) async {
    try {
      final res = await authorizedRequest((token) => http.post(
            Uri.parse('$REST_URL/api/users/block/$targetUserId'),
            headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
          ));
      if (res.statusCode == 200 || res.statusCode == 201) {
        _blockedUserIds.add(targetUserId);
        notifyListeners();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> unblockUser(String targetUserId) async {
    try {
      final res = await authorizedRequest((token) => http.delete(
            Uri.parse('$REST_URL/api/users/block/$targetUserId'),
            headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
          ));
      if (res.statusCode == 200 || res.statusCode == 204) {
        _blockedUserIds.remove(targetUserId);
        notifyListeners();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> fetchBlockedUsers() async {
    try {
      final res = await authorizedRequest((token) => http.get(
            Uri.parse('$REST_URL/api/users/block'),
            headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
          ));
      if (res.statusCode == 200) {
        final List list = json.decode(res.body);
        _blockedUserIds.clear();
        for (final item in list) {
          if (item is Map && item['userId'] != null) {
            _blockedUserIds.add(item['userId'].toString());
          }
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  bool isUserBlocked(String userId) => _blockedUserIds.contains(userId);

  String? get currentUserId {
    final payload = _jwtPayload;
    if (payload == null) return null;
    final value = payload['sub'] ?? payload['userId'] ?? payload['id'];
    return value is String ? value : value?.toString();
  }

  String? get currentSessionId {
    final payload = _jwtPayload;
    if (payload == null) return null;
    final value = payload['sid'] ?? payload['sessionId'];
    return value is String ? value : value?.toString();
  }

  Map<String, dynamic>? get _jwtPayload {
    final token = _accessToken;
    if (token == null) return null;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      return json.decode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  AuthProvider() { _init(); }

  Future<void> loadSavedAccounts() async {
    _savedAccounts = await AccountManager.getAll();
    notifyListeners();
  }

  Future<bool> isCurrentAccountSaved() async {
    final uid = currentUserId;
    if (uid == null || uid.isEmpty) return false;
    final accounts = await AccountManager.getAll();
    return accounts.any((a) => a.userId == uid);
  }

  Future<void> saveCurrentAccount() async {
    final uid = currentUserId;
    final user = _currentUser;
    final rt = _refreshToken;
    if (uid != null && uid.isNotEmpty && rt != null && rt.isNotEmpty) {
      await AccountManager.saveAccount(SavedAccount(
        userId: uid,
        email: user?.email ?? '',
        username: user?.username ?? '',
        profileImageUrl: user?.profileImageUrl,
        refreshToken: rt,
        accessToken: _accessToken,
      ));
      await loadSavedAccounts();
    }
  }

  Future<void> removeSavedAccount(String userId) async {
    await AccountManager.removeAccount(userId);
    await loadSavedAccounts();
  }

  Future<SavedAccountLoginResult> loginWithSavedAccount(String userId) async {
    if (_isLoading) return SavedAccountLoginResult(success: false);
    final account = await AccountManager.getAccount(userId);
    if (account == null) {
      return SavedAccountLoginResult(
        success: false,
        error: 'Saved account profile not found.',
      );
    }
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final ok = await switchToAccount(userId);
      _isLoading = false;
      notifyListeners();
      if (ok) {
        await loadSavedAccounts();
        return SavedAccountLoginResult(success: true);
      } else {
        _errorMessage =
            'Session expired for ${account.username}. Please enter your password.';
        return SavedAccountLoginResult(
          success: false,
          emailOrUsername: account.email.isNotEmpty ? account.email : account.username,
          error: _errorMessage,
        );
      }
    } catch (e) {
      _isLoading = false;
      _errorMessage = 'Could not sign in to ${account.username}.';
      notifyListeners();
      return SavedAccountLoginResult(
        success: false,
        emailOrUsername: account.email.isNotEmpty ? account.email : account.username,
        error: _errorMessage,
      );
    }
  }

  Future<void> _init() async {
    await loadSavedAccounts();
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString(_accessKey);
    _refreshToken = prefs.getString(_refreshKey);
    final needsRefresh = _accessToken == null || _isExpired(_accessToken!);
    if (needsRefresh) {
      if (_refreshToken != null) {
        final success = await refreshAccessToken();
        if (success && _accessToken != null) await _fetchUserProfile(_accessToken!);
      } else {
        await logout(removeSaved: false);
      }
    } else if (_accessToken != null) {
      await _fetchUserProfile(_accessToken!);
    }
    _isInitialized = true;
    notifyListeners();
  }

  Future<void> _fetchUserProfile(String token, {bool syncTokens = true}) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/principal'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        _currentUser = UserResponse.fromJson(json.decode(response.body));
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('user_id', _currentUser!.id);
        await prefs.setString('username', _currentUser!.username);
        notifyListeners();
        if (syncTokens) {
          syncFcmToken();
          syncPushTokens();
          _bindTokenRefreshListener();
        }
        unawaited(E2eeService.instance.ensureIdentityKeyUploaded(this));
      }
    } catch (e) {
      debugPrint('[AuthProvider] Could not load profile: $e');
    }
  }

  Future<void> refreshProfile() async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return;
    await _fetchUserProfile(token, syncTokens: false);
  }

  void _bindTokenRefreshListener() {
    if (_tokenRefreshBound) return;
    _tokenRefreshBound = true;
    try {
      FirebaseMessaging.instance.onTokenRefresh.listen((_) {
        if (_accessToken != null && _accessToken!.isNotEmpty) {
          syncFcmToken();
          syncPushTokens();
        }
      });
    } catch (e) {
      debugPrint('[FCM Token] onTokenRefresh bind skipped: $e');
    }
  }

  Future<void> syncFcmToken() async {
    await syncPushTokens();
  }

  bool _isExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final payload = json.decode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map<String, dynamic>;
      final exp = payload['exp'];
      if (exp is! num) return false;
      final expiry = DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000);
      return DateTime.now().isAfter(expiry.subtract(const Duration(seconds: 30)));
    } catch (_) { return false; }
  }

  Future<void> _saveTokens(String access, String? refresh) async {
    final prevUid = currentUserId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accessKey, access);
    _accessToken = access;
    if (refresh != null) {
      await prefs.setString(_refreshKey, refresh);
      _refreshToken = refresh;
    }
    final nextUid = currentUserId;
    if (prevUid != null && prevUid != nextUid) {
      _currentUser = null;
      await prefs.remove('username');
    }
    if (nextUid != null && nextUid.isNotEmpty) {
      await prefs.setString('user_id', nextUid);
    }
    notifyListeners();
  }

  Future<bool> refreshAccessToken() {
    final inFlight = _refreshing;
    if (inFlight != null) return inFlight.future;
    final completer = _refreshing = Completer<bool>();
    _doRefresh().then(completer.complete).whenComplete(() => _refreshing = null);
    return completer.future;
  }

  Future<bool> _doRefresh() async {
    final rt = _refreshToken;
    if (rt == null || rt.trim().isEmpty) { await logout(removeSaved: false); return false; }
    try {
      final response = await http.post(Uri.parse('$baseUrl/refresh'),
          headers: {'Content-Type': 'application/json'}, body: json.encode({'refreshToken': rt})).timeout(_timeout);
      if (response.statusCode == 200) {
        final auth = AuthResponse.fromJson(json.decode(response.body));
        final nextRt = auth.refreshToken.isNotEmpty ? auth.refreshToken : rt;
        await _saveTokens(auth.accessToken, nextRt);
        await _fetchUserProfile(auth.accessToken);
        if (_currentUser != null) {
          await AccountManager.updateAccount(
            userId: _currentUser!.id,
            refreshToken: nextRt,
            username: _currentUser!.username,
            profileImageUrl: _currentUser!.profileImageUrl,
            accessToken: auth.accessToken,
          );
          await loadSavedAccounts();
        }
        return true;
      }
      if (response.statusCode == 429) {
        _errorMessage = _responseMessage(
          response,
          'Too many requests. Please wait a moment and try again.',
        );
        final retryAfter = int.tryParse(response.headers['retry-after'] ?? '');
        if (retryAfter != null && retryAfter > 0) {
          _startAuthCooldown(retryAfter);
        }
        return false;
      }
      if (response.statusCode == 403) {
        _errorMessage = _responseMessage(
          response,
          'Access denied by security policy.',
        );
        await logout(removeSaved: false);
        return false;
      }
      _errorMessage = 'Session expired. Please log in again.';
      await logout(removeSaved: false);
      return false;
    } catch (_) { return false; }
  }

  Future<http.Response> authorizedRequest(Future<http.Response> Function(String token) send) async {
    var token = _accessToken;
    if (token == null) {
      throw StateError('Not authenticated');
    }
    if (_isExpired(token)) {
      final refreshed = await refreshAccessToken();
      if (!refreshed) {
        await logout(removeSaved: false);
        throw StateError('Session expired');
      }
      token = _accessToken!;
    }
    var response = await send(token).timeout(_timeout);
    if (response.statusCode == 401) {
      final refreshed = await refreshAccessToken();
      if (refreshed) {
        response = await send(_accessToken!).timeout(_timeout);
        if (response.statusCode == 401) {
          await logout(removeSaved: false);
          throw StateError('Unauthorized access');
        }
      } else {
        await logout(removeSaved: false);
        throw StateError('Session refresh failed');
      }
    }
    return response;
  }

  Future<String?> updateUsername(String username) async {
    try {
      final trimmed = username.trim();
      final response = await authorizedRequest(
        (token) => http.put(
          Uri.parse('$baseUrl/username'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: json.encode({'username': trimmed}),
        ),
      );
      if (response.statusCode == 200) {
        if (response.body.isNotEmpty) {
          final decoded = json.decode(response.body);
          if (decoded is Map<String, dynamic> && decoded['id'] != null) {
            _currentUser = UserResponse.fromJson(decoded);
          } else if (_accessToken != null) {
            await _fetchUserProfile(_accessToken!, syncTokens: false);
          }
        } else if (_accessToken != null) {
          await _fetchUserProfile(_accessToken!, syncTokens: false);
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'username',
          _currentUser?.username ?? trimmed,
        );
        _needsUsernameSetup = false;
        notifyListeners();
        return null;
      }
      return _responseMessage(response, 'Could not update username.');
    } catch (error) {
      return _friendlyError(error);
    }
  }

  Future<String?> updateProfile({required String username, required String email}) async {
    try {
      final response = await authorizedRequest((token) => http.put(Uri.parse('$baseUrl/profile'), headers: {
        'Content-Type': 'application/json', 'Authorization': 'Bearer $token',
      }, body: json.encode({'username': username.trim(), 'email': email.trim()})));
      if (response.statusCode == 200) {
        _currentUser = UserResponse.fromJson(json.decode(response.body));
        if (_currentUser != null) {
          await AccountManager.updateAccount(
            userId: _currentUser!.id,
            email: _currentUser!.email,
            username: _currentUser!.username,
            profileImageUrl: _currentUser!.profileImageUrl,
          );
          await loadSavedAccounts();
        }
        notifyListeners();
        return null;
      }
      return _responseMessage(response, 'Could not update your profile.');
    } catch (error) { return _friendlyError(error); }
  }

  Future<String?> uploadUserImage(XFile image, {required bool foreground}) async {
    const uploadTimeout = Duration(seconds: 60);
    try {
      final bytes = await image.readAsBytes();
      final endpoint = foreground ? 'profile/foreground' : 'profile/image';
      String mimeType = image.mimeType ?? _mimeFromExtension(image.name);

      var token = _accessToken;
      if (token == null) return 'Not authenticated. Please log in again.';
      if (_isExpired(token)) {
        if (!await refreshAccessToken()) return 'Session expired. Please log in again.';
        token = _accessToken!;
      }

      Future<http.Response> doUpload(String tkn) async {
        final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/$endpoint'));
        request.headers['Authorization'] = 'Bearer $tkn';
        request.files.add(http.MultipartFile.fromBytes(
          'file', bytes,
          filename: image.name.isNotEmpty ? image.name : 'profile-image.jpg',
          contentType: MediaType.parse(mimeType),
        ));
        final streamed = await request.send().timeout(uploadTimeout);
        return http.Response.fromStream(streamed).timeout(uploadTimeout);
      }

      var response = await doUpload(token);

      if (response.statusCode == 401) {
        if (await refreshAccessToken()) {
          response = await doUpload(_accessToken!);
        } else {
          await logout(removeSaved: false);
          return 'Session expired. Please log in again.';
        }
      }

      if (response.statusCode == 200) {
        _currentUser = UserResponse.fromJson(json.decode(response.body));
        if (_currentUser != null) {
          await AccountManager.updateAccount(
            userId: _currentUser!.id,
            profileImageUrl: _currentUser!.profileImageUrl,
          );
          await loadSavedAccounts();
        }
        notifyListeners();
        return null;
      }
      debugPrint('[uploadUserImage] HTTP ${response.statusCode}: ${response.body}');
      return _responseMessage(response, 'Could not upload the image (HTTP ${response.statusCode}).');
    } on TimeoutException {
      return 'Upload timed out. The server may be starting up — please try again in a moment.';
    } catch (error) {
      debugPrint('[uploadUserImage] Error: $error');
      return _friendlyError(error);
    }
  }

  String _mimeFromExtension(String filename) {
    final ext = filename.split('.').last.toLowerCase();
    switch (ext) {
      case 'jpg':
      case 'jpeg': return 'image/jpeg';
      case 'png':  return 'image/png';
      case 'gif':  return 'image/gif';
      case 'webp': return 'image/webp';
      case 'heic':
      case 'heif': return 'image/heic';
      default:     return 'image/jpeg';
    }
  }

  Future<String?> changePassword({required String currentPassword, required String newPassword}) async {
    try {
      final response = await authorizedRequest((token) => http.put(Uri.parse('$baseUrl/change-password'), headers: {
        'Content-Type': 'application/json', 'Authorization': 'Bearer $token',
      }, body: json.encode({'currentPassword': currentPassword, 'newPassword': newPassword})));
      if (response.statusCode == 204 || response.statusCode == 200) return null;
      return _responseMessage(response, 'Could not change your password.');
    } catch (error) { return _friendlyError(error); }
  }

  String _responseMessage(http.Response response, String fallback) {
    try {
      final body = json.decode(response.body);
      if (body is Map<String, dynamic> && body['message'] is String) return body['message'] as String;
    } catch (_) {}
    return fallback;
  }

  String _friendlyError(Object error) {
    if (error is TimeoutException) return 'Request timed out. Please try again.';
    if (error is StateError) return error.message;
    return 'Connection error. Please try again.';
  }

  static const String _googleWebClientId =
      '17738791511-f6p1erjnfnntie7qmiusmdlqaat3sk0u.apps.googleusercontent.com';

  Future<void> ensureGoogleSignInInitialized() async {
    if (!_googleSignInInitialized) {
      final existing = _googleInitFuture;
      if (existing != null) {
        await existing;
      } else {
        final future = _initializeGoogleSignInPlatform();
        _googleInitFuture = future;
        await future;
      }
    }
    _bindGoogleAuthEvents();
  }

  static Future<void> _initializeGoogleSignInPlatform() async {
    try {
      await GoogleSignIn.instance.initialize(
        clientId: kIsWeb ? _googleWebClientId : null,
        serverClientId: kIsWeb ? null : _googleWebClientId,
      );
      _googleSignInInitialized = true;
    } catch (_) {
      _googleInitFuture = null;
      rethrow;
    }
  }

  void _bindGoogleAuthEvents() {
    if (_googleAuthEventsSub != null) return;
    _googleAuthEventsSub = GoogleSignIn.instance.authenticationEvents.listen(
      (event) => unawaited(_handleGoogleAuthEvent(event)),
      onError: _handleGoogleAuthError,
    );
  }

  String _formatGoogleSignInException(GoogleSignInException e) {
    final desc = e.description?.trim();
    if (desc != null && desc.isNotEmpty) {
      return 'Google sign-in failed (${e.code.name}): $desc';
    }
    return 'Google sign-in failed (${e.code.name}).';
  }

  String? _handleGoogleSignInException(GoogleSignInException e) {
    debugPrint(
      '[GoogleSignIn] exception code=${e.code.name} description=${e.description} details=${e.details}',
    );
    if (e.code == GoogleSignInExceptionCode.canceled) {
      final lower = (e.description ?? '').toLowerCase();
      final looksLikeSetupError = lower.contains('developer') ||
          lower.contains('28444') ||
          lower.contains('12500') ||
          lower.contains('caller') ||
          lower.contains('sha') ||
          lower.contains('oauth') ||
          lower.contains('client') ||
          lower.contains('reauth') ||
          lower.contains('config') ||
          lower.contains('provider');
      if (looksLikeSetupError) {
        return _formatGoogleSignInException(e);
      }
      return null;
    }
    return _formatGoogleSignInException(e);
  }

  void _handleGoogleAuthError(Object error) {
    if (GoogleSignIn.instance.supportsAuthenticate()) return;
    if (error is GoogleSignInException) {
      _errorMessage = _handleGoogleSignInException(error);
    } else {
      debugPrint('[GoogleSignIn] auth stream error: $error');
      _errorMessage = 'Google sign-in error: $error';
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _handleGoogleAuthEvent(
    GoogleSignInAuthenticationEvent event,
  ) async {
    switch (event) {
      case GoogleSignInAuthenticationEventSignIn(:final user):
        if (GoogleSignIn.instance.supportsAuthenticate()) return;
        if (isAuthenticated || _isLoading || _googleTokenExchangeInFlight) {
          return;
        }
        if (isInAuthCooldown) {
          _errorMessage =
              'Too many attempts. Please wait ${authCooldownRemainingSeconds}s before trying again.';
          notifyListeners();
          return;
        }
        _isLoading = true;
        _errorMessage = null;
        notifyListeners();
        try {
          await _exchangeGoogleIdToken(user.authentication.idToken);
        } finally {
          _isLoading = false;
          notifyListeners();
        }
      case GoogleSignInAuthenticationEventSignOut():
        break;
    }
  }

  Future<bool> _exchangeGoogleIdToken(
    String? idToken, {
    String? username,
  }) async {
    if (_googleTokenExchangeInFlight || isInAuthCooldown) return false;
    if (idToken == null || idToken.isEmpty) {
      debugPrint('[GoogleSignIn] missing idToken from GoogleSignInAccount');
      _errorMessage =
          'Could not obtain Google ID token. Verify your Google OAuth client configuration.';
      return false;
    }

    _googleTokenExchangeInFlight = true;
    try {
      final profile = await DeviceLocationService.currentProfile();
      final request = LoginRequest.google(
        idToken: idToken,
        username: username,
        location: profile.location,
        deviceName: profile.deviceName,
        deviceType: profile.deviceType,
      );
      final langCode = await _activeAppLanguageCode();
      debugPrint('[GoogleSignIn] POST $baseUrl/login (GOOGLE)');
      final response = await http
          .post(
            Uri.parse('$baseUrl/login'),
            headers: {
              'Content-Type': 'application/json',
              'Accept-Language': langCode,
            },
            body: json.encode(request.toJson()),
          )
          .timeout(_timeout);

      debugPrint('[GoogleSignIn] /login status=${response.statusCode}');
      if (response.statusCode == 200 || response.statusCode == 201) {
        final auth = AuthResponse.fromJson(json.decode(response.body));
        await _completeAuthSession(auth);
        _errorMessage = null;
        return true;
      }
      _handleAuthErrorResponse(response, 'Google sign-in failed.');
    } on TimeoutException {
      debugPrint('[GoogleSignIn] /login timed out');
      _errorMessage = 'Connection timed out. Please try again.';
    } catch (e) {
      debugPrint('[GoogleSignIn] /login error: $e');
      _errorMessage = 'Google sign-in error: $e';
    } finally {
      _googleTokenExchangeInFlight = false;
    }
    return false;
  }

  Future<void> _completeAuthSession(AuthResponse auth) async {
    await _saveTokens(auth.accessToken, auth.refreshToken);
    await _fetchUserProfile(auth.accessToken);
    if (_currentUser != null) {
      await AccountManager.saveAccount(SavedAccount(
        userId: _currentUser!.id,
        email: _currentUser!.email,
        username: _currentUser!.username,
        profileImageUrl: _currentUser!.profileImageUrl,
        refreshToken: auth.refreshToken,
        accessToken: auth.accessToken,
      ));
      await loadSavedAccounts();
    }
    _needsUsernameSetup = auth.isNewUser;
    _errorMessage = null;
  }

  void _handleAuthErrorResponse(http.Response response, String fallback) {
    if (response.statusCode == 429) {
      final retryAfter =
          int.tryParse(response.headers['retry-after'] ?? '') ?? 60;
      _startAuthCooldown(retryAfter);
      _errorMessage = _responseMessage(
        response,
        'Too many attempts. Please wait ${retryAfter}s before trying again.',
      );
      return;
    }
    if (response.statusCode == 403) {
      _errorMessage = _responseMessage(
        response,
        'Access denied by security policy.',
      );
      return;
    }
    _errorMessage = _responseMessage(response, fallback);
  }

  Future<bool> login(String email, String password) async {
    if (_isLoading || isInAuthCooldown) return false;
    _isLoading = true; _errorMessage = null; notifyListeners();
    try {
      final profile = await DeviceLocationService.currentProfile();
      final request = LoginRequest(email: email, password: password, location: profile.location,
          deviceName: profile.deviceName, deviceType: profile.deviceType);
      final response = await http.post(Uri.parse('$baseUrl/login'), headers: {'Content-Type': 'application/json'},
          body: json.encode(request.toJson())).timeout(_timeout);
      if (response.statusCode == 200) {
        final auth = AuthResponse.fromJson(json.decode(response.body));
        await _completeAuthSession(auth);
        _isLoading = false; notifyListeners(); return true;
      }
      _handleAuthErrorResponse(response, 'Invalid email or password');
    } on TimeoutException { _errorMessage = 'Connection timed out. Please try again.'; }
    catch (e) { _errorMessage = 'Network error: $e'; }
    _isLoading = false; notifyListeners(); return false;
  }

  Future<bool> loginWithGoogle({String? username}) async {
    if (_isLoading || isInAuthCooldown) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await ensureGoogleSignInInitialized();
      if (!kIsWeb) {
        try {
          await GoogleSignIn.instance.signOut();
        } catch (_) {}
      }
      GoogleSignInAccount? account;
      if (GoogleSignIn.instance.supportsAuthenticate()) {
        account = await GoogleSignIn.instance.authenticate();
      } else {
        final future =
            GoogleSignIn.instance.attemptLightweightAuthentication();
        if (future != null) {
          account = await future;
        }
      }
      if (account == null) {
        _errorMessage = kIsWeb
            ? 'Please click the Continue with Google button below to sign in.'
            : 'Google Sign-In was cancelled or is unavailable on this device.';
        _isLoading = false;
        notifyListeners();
        return false;
      }

      final success = await _exchangeGoogleIdToken(
        account.authentication.idToken,
        username: username,
      );
      _isLoading = false;
      notifyListeners();
      return success;
    } on GoogleSignInException catch (e) {
      _errorMessage = _handleGoogleSignInException(e);
    } on TimeoutException {
      debugPrint('[GoogleSignIn] loginWithGoogle timed out');
      _errorMessage = 'Connection timed out. Please try again.';
    } catch (e) {
      debugPrint('[GoogleSignIn] loginWithGoogle error: $e');
      _errorMessage = 'Google sign-in error: $e';
    }
    _isLoading = false;
    notifyListeners();
    return false;
  }

  Future<String> _activeAppLanguageCode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('app_language_code')?.trim();
      if (saved != null && saved.isNotEmpty) return saved;
    } catch (_) {}
    return 'en';
  }

  Future<bool> syncPreferredLanguage(String languageCode) async {
    final code = languageCode.trim();
    if (code.isEmpty || !isAuthenticated) return false;
    try {
      final response = await authorizedRequest(
        (token) => http.put(
          Uri.parse('$baseUrl/language'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: json.encode({'language': code}),
        ),
      ).timeout(_timeout);
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) {
          _currentUser = UserResponse.fromJson(decoded);
        } else if (_currentUser != null) {
          _currentUser = _currentUser!.copyWith(preferredLanguage: code);
        }
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('syncPreferredLanguage error: $e');
    }
    return false;
  }

  Future<bool> register(String email, String username, String password) async {
    if (_isLoading || isInAuthCooldown) return false;
    _isLoading = true; _errorMessage = null; notifyListeners();
    try {
      final langCode = await _activeAppLanguageCode();
      final request = RegisterRequest(email: email, username: username, password: password);
      final response = await http.post(
        Uri.parse('$baseUrl/register'),
        headers: {
          'Content-Type': 'application/json',
          'Accept-Language': langCode,
        },
        body: json.encode(request.toJson()),
      ).timeout(_timeout);
      if (response.statusCode == 201 || response.statusCode == 200) {
        final auth = AuthResponse.fromJson(json.decode(response.body));
        await _completeAuthSession(auth);
        _isLoading = false; notifyListeners(); return true;
      }
      _handleAuthErrorResponse(response, 'Registration failed');
    } on TimeoutException { _errorMessage = 'Connection timed out. Please try again.'; }
    catch (e) { _errorMessage = 'Network error: $e'; }
    _isLoading = false; notifyListeners(); return false;
  }

  Future<({bool ok, String? error})> revokeDeviceSession(
    String sessionId,
  ) async {
    final trimmed = sessionId.trim();
    if (trimmed.isEmpty) return (ok: false, error: 'Invalid session ID.');
    try {
      final response = await authorizedRequest(
        (token) => http.delete(
          Uri.parse('$baseUrl/devices/$trimmed'),
          headers: {'Authorization': 'Bearer $token'},
        ),
      ).timeout(_timeout);
      if (response.statusCode == 200 || response.statusCode == 204) {
        return (ok: true, error: null);
      }
      String? msg;
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map) {
          msg = (decoded['message'] ?? decoded['error'])?.toString();
        }
      } catch (_) {}
      return (
        ok: false,
        error: (msg != null && msg.isNotEmpty)
            ? msg
            : 'Could not revoke session (${response.statusCode}).',
      );
    } catch (e) {
      debugPrint('revokeDeviceSession error: $e');
      return (ok: false, error: 'Network error while revoking session.');
    }
  }

  Future<bool> syncCurrentDevice({bool askPermission = true}) async {
    final token = _accessToken;
    if (token == null || token.isEmpty) return false;
    try {
      final location = await DeviceLocationService.requestLocation(askPermission: askPermission);
      final response = await http.put(
        Uri.parse('$baseUrl/devices/location'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode(location?.toJson() ?? <String, dynamic>{}),
      ).timeout(_timeout);
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) { debugPrint('AuthProvider: could not sync the device: $e'); return false; }
  }

  Future<void> syncPushTokens() async {
    if (_accessToken == null || _accessToken!.isEmpty) return;
    try {
      final voipToken = await CallKitService.getVoipToken();
      final fcmToken = await CallKitService.getFcmToken();
      final deviceId = await CallDeviceIdentity.getOrCreate();
      debugPrint('[PushTokens] FCM Token: $fcmToken');
      debugPrint('[PushTokens] VoIP Token: $voipToken');

      final res = await authorizedRequest((token) => http.put(
            Uri.parse('$baseUrl/devices/current/push-tokens'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
              if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
            },
            body: json.encode({
              'fcmToken': fcmToken,
              'voipToken': voipToken,
              if (deviceId.isNotEmpty) 'deviceId': deviceId,
            }),
          ));
      debugPrint(
        '[PushTokens] Synced with /devices/current/push-tokens -> HTTP ${res.statusCode}',
      );
    } catch (e) {
      debugPrint('AuthProvider: could not sync push tokens: $e');
    }
  }

  Future<void> logout({bool removeSaved = false}) async {
    final token = _accessToken;
    if (token != null && token.isNotEmpty) {
      try {
        await http.post(
          Uri.parse('$baseUrl/logout'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    final userId = currentUserId ?? prefs.getString('user_id');
    await prefs.remove(_accessKey);
    await prefs.remove(_refreshKey);
    await prefs.remove('user_id');
    await prefs.remove('username');
    _accessToken = null; _refreshToken = null; _currentUser = null;
    _needsUsernameSetup = false;
    _errorMessage = null;
    if (_googleSignInInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    if (userId != null && userId.isNotEmpty) {
      await CacheService.clearUser(userId);
      if (removeSaved) {
        await AccountManager.removeAccount(userId);
      }
    }
    await AccountManager.clearActiveUserId();
    await loadSavedAccounts();
    E2eeService.instance.clearMemoryCaches();
    PresenceService().clear();
    CallRegistry().clear();
    notifyListeners();
  }

  Future<void> logoutAll() async {
    final token = _accessToken;
    if (token != null && token.isNotEmpty) {
      try {
        await http.post(
          Uri.parse('$baseUrl/logout-all'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    await logout(removeSaved: true);
  }

  Future<bool> switchToAccount(String userId) async {
    final saved = await AccountManager.getAccount(userId);
    if (saved == null || saved.refreshToken.isEmpty) return false;

    _isLoading = true; notifyListeners();
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'refreshToken': saved.refreshToken}),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final auth = AuthResponse.fromJson(json.decode(response.body));
        await _saveTokens(auth.accessToken, auth.refreshToken);
        await _fetchUserProfile(auth.accessToken);
        await AccountManager.updateAccount(
          userId: userId,
          refreshToken: auth.refreshToken,
          username: _currentUser?.username,
          profileImageUrl: _currentUser?.profileImageUrl,
          accessToken: auth.accessToken,
        );
        await AccountManager.setActiveUserId(userId);
        await loadSavedAccounts();
        _isLoading = false; notifyListeners(); return true;
      }
      await AccountManager.removeAccount(userId);
      await loadSavedAccounts();
      _isLoading = false; notifyListeners(); return false;
    } catch (e) {
      debugPrint('switchToAccount error: $e');
      _isLoading = false; notifyListeners(); return false;
    }
  }

  Future<bool> switchAccount(String userId, ConversationProviderResetter? resetter) async {
    final oldUserId = currentUserId;
    final oldRt = _refreshToken;
    if (oldUserId != null && oldRt != null && oldRt.isNotEmpty) {
      await AccountManager.updateAccount(
        userId: oldUserId,
        refreshToken: oldRt,
        username: _currentUser?.username,
        profileImageUrl: _currentUser?.profileImageUrl,
        accessToken: _accessToken,
      );
    }

    final ok = await switchToAccount(userId);
    if (ok) {
      E2eeService.instance.clearMemoryCaches();
      PresenceService().clear();
      CallRegistry().clear();
      if (oldUserId != null && oldUserId != userId) {
        await CacheService.clearUser(oldUserId);
      }
      resetter?.call();
    }
    return ok;
  }

  Future<void> softLogout() async {
    final oldUserId = currentUserId;
    final oldRt = _refreshToken;
    if (oldUserId != null && oldRt != null && oldRt.isNotEmpty) {
      await AccountManager.updateAccount(
        userId: oldUserId,
        refreshToken: oldRt,
        username: _currentUser?.username,
        profileImageUrl: _currentUser?.profileImageUrl,
        accessToken: _accessToken,
      );
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_accessKey);
    await prefs.remove(_refreshKey);
    await prefs.remove('user_id');
    await prefs.remove('username');
    await AccountManager.clearActiveUserId();
    _accessToken = null;
    _refreshToken = null;
    _currentUser = null;
    _needsUsernameSetup = false;
    _errorMessage = null;
    await loadSavedAccounts();
    E2eeService.instance.clearMemoryCaches();
    PresenceService().clear();
    CallRegistry().clear();
    notifyListeners();
  }
}
