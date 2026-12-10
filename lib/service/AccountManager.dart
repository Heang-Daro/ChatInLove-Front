import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A single saved account profile stored securely on the device.
class SavedAccount {
  final String userId;
  final String email;
  final String username;
  final String? name;
  final String? profileImageUrl;

  /// The refresh token stored securely so the session can be restored without
  /// asking for the password again.
  final String refreshToken;

  /// Optional auth token.
  final String? accessToken;

  const SavedAccount({
    required this.userId,
    required this.email,
    required this.username,
    this.name,
    this.profileImageUrl,
    required this.refreshToken,
    this.accessToken,
  });

  String get displayName {
    if (name != null && name!.trim().isNotEmpty) return name!.trim();
    if (username.trim().isNotEmpty) return username.trim();
    return email;
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'email': email,
        'username': username,
        'name': name,
        'profileImageUrl': profileImageUrl,
        'refreshToken': refreshToken,
        'accessToken': accessToken,
      };

  factory SavedAccount.fromJson(Map<String, dynamic> j) => SavedAccount(
        userId: j['userId']?.toString() ?? '',
        email: j['email']?.toString() ?? '',
        username: j['username']?.toString() ?? '',
        name: j['name']?.toString(),
        profileImageUrl:
            j['profileImageUrl']?.toString() ?? j['avatarUrl']?.toString(),
        refreshToken: j['refreshToken']?.toString() ?? '',
        accessToken: j['accessToken']?.toString(),
      );

  SavedAccount copyWith({
    String? email,
    String? username,
    String? name,
    String? profileImageUrl,
    String? refreshToken,
    String? accessToken,
  }) =>
      SavedAccount(
        userId: userId,
        email: email ?? this.email,
        username: username ?? this.username,
        name: name ?? this.name,
        profileImageUrl: profileImageUrl ?? this.profileImageUrl,
        refreshToken: refreshToken ?? this.refreshToken,
        accessToken: accessToken ?? this.accessToken,
      );
}

/// Manages a list of saved accounts on this device using FlutterSecureStorage.
class AccountManager {
  AccountManager._();

  static const _secureStorage = FlutterSecureStorage();
  static const _listKey = 'saved_accounts_secure_v1';
  static const _activeKey = 'active_account_id_secure_v1';

  // Legacy keys for fallback migration
  static const _legacyListKey = 'saved_accounts_v1';
  static const _legacyActiveKey = 'active_account_id';

  // ---------------------------------------------------------------------------
  // Read
  // ---------------------------------------------------------------------------

  static Future<List<SavedAccount>> getAll() async {
    try {
      String? raw = await _secureStorage.read(key: _listKey);
      if (raw == null || raw.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString(_legacyListKey);
        if (raw != null && raw.isNotEmpty) {
          await _secureStorage.write(key: _listKey, value: raw);
        }
      }
      if (raw == null || raw.isEmpty) return [];
      final list = json.decode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(SavedAccount.fromJson)
          .toList();
    } catch (e) {
      debugPrint('AccountManager.getAll error: $e');
      return [];
    }
  }

  static Future<String?> getActiveUserId() async {
    try {
      String? activeId = await _secureStorage.read(key: _activeKey);
      if (activeId == null || activeId.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        activeId = prefs.getString(_legacyActiveKey);
      }
      return activeId;
    } catch (_) {
      return null;
    }
  }

  static Future<SavedAccount?> getAccount(String userId) async {
    final all = await getAll();
    try {
      return all.firstWhere((a) => a.userId == userId);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Write
  // ---------------------------------------------------------------------------

  /// Adds or updates a saved account and marks it as active.
  static Future<void> saveAccount(SavedAccount account) async {
    try {
      final all = await getAll();
      final idx = all.indexWhere((a) => a.userId == account.userId);
      if (idx >= 0) {
        all[idx] = account;
      } else {
        all.add(account);
      }
      await _persist(all);
      await setActiveUserId(account.userId);
    } catch (e) {
      debugPrint('AccountManager.saveAccount error: $e');
    }
  }

  static Future<void> setActiveUserId(String userId) async {
    try {
      await _secureStorage.write(key: _activeKey, value: userId);
    } catch (e) {
      debugPrint('AccountManager.setActiveUserId error: $e');
    }
  }

  static Future<void> clearActiveUserId() async {
    try {
      await _secureStorage.delete(key: _activeKey);
    } catch (e) {
      debugPrint('AccountManager.clearActiveUserId error: $e');
    }
  }

  /// Updates only the mutable fields without replacing the whole record.
  static Future<void> updateAccount({
    required String userId,
    String? email,
    String? username,
    String? name,
    String? profileImageUrl,
    String? refreshToken,
    String? accessToken,
  }) async {
    final all = await getAll();
    final idx = all.indexWhere((a) => a.userId == userId);
    if (idx < 0) return;
    all[idx] = all[idx].copyWith(
      email: email,
      username: username,
      name: name,
      profileImageUrl: profileImageUrl,
      refreshToken: refreshToken,
      accessToken: accessToken,
    );
    await _persist(all);
  }

  /// Removes a saved account.
  static Future<void> removeAccount(String userId) async {
    final all = await getAll();
    all.removeWhere((a) => a.userId == userId);
    await _persist(all);
  }

  static Future<void> _persist(List<SavedAccount> accounts) async {
    try {
      await _secureStorage.write(
        key: _listKey,
        value: json.encode(accounts.map((a) => a.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('AccountManager._persist error: $e');
    }
  }
}
