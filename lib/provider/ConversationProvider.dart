import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stomp_dart_client/stomp_frame.dart';
import 'package:uuid/uuid.dart';
import 'package:love_in_chat/model/Response/ConversationMemberResponse.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/LiveLocationSessionModel.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/ConversationStatus.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';

import '../api/api.dart';
import '../model/Response/ChatEventType.dart';
import '../model/Response/UserResponse.dart';
import '../service/AccountManager.dart';
import '../service/CacheService.dart';
import '../service/CallDeviceIdentity.dart';
import '../service/CallKitService.dart';
import '../service/CallOverlayController.dart';
import '../service/CallRegistry.dart';
import '../service/CallRingtoneService.dart';
import '../service/CallSignalingService.dart';
import '../service/E2eeService.dart';
import '../service/EncryptedMediaService.dart';
import '../service/IceServersProvider.dart';
import '../service/LiveLocationBackgroundService.dart';
import '../service/MediaCompressionService.dart';
import '../service/PresenceService.dart';
import '../service/StompService.dart';
import '../service/ResumableUploadManager.dart';
import '../util/DateTimeHelper.dart';
import '../screen/message/GroupCallMessageCard.dart';
import 'AuthProvider.dart';

class _PendingOutgoingPayload {
  final String tempId;
  final String conversationId;
  final String content;
  final MessageType type;
  final List<int>? bytes;
  final String? fileName;
  final File? file;
  final MessageType? overrideType;
  final String? callbackData;
  final MessageMetadata? metadata;
  final bool forceE2eeEncrypt;
  String? decryptedContentOverride;
  MessageResponse snapshot;

  _PendingOutgoingPayload({
    required this.tempId,
    required this.conversationId,
    required this.content,
    required this.type,
    required this.snapshot,
    this.bytes,
    this.fileName,
    this.file,
    this.overrideType,
    this.callbackData,
    this.metadata,
    this.forceE2eeEncrypt = false,
  });
}

class ConversationProvider extends ChangeNotifier {
  final Map<String, _PendingOutgoingPayload> _pendingPayloads = {};
  final String baseUrl = "${REST_URL}/api/conversations";
  final StompService _stompService = StompService();
  final IceServersProvider _iceServersProvider = IceServersProvider();
  CallSignalingService? _callSignaling;
  StreamSubscription? _incomingCallSub; // guard: cancelled on reconnect
  StreamSubscription? _callWaitingSub;
  StreamSubscription? _callBusySub;
  StreamSubscription? _callSyncSub;
  StreamSubscription? _callCollisionSub;
  StreamSubscription? _cancelRingingSub;
  StreamSubscription? _callEndedSub;
  StreamSubscription? _takeoverRequestSub;
  Function(StompFrame)? _keySyncSignalCallback;
  VoidCallback? _stompConnectCallback;
  DateTime? _lastIncomingKeySyncPromptAt;
  KeySyncApprovalRequest? _pendingKeySyncRequest;
  String? _ownKeySyncFingerprint;
  bool _retryingPendingDecrypt = false;
  final Set<String> _decryptingMessageIds = {};
  final Set<String> _failedDecryptMessageIds = {};
  bool _hasMissingServerE2eeKey = false;
  bool _e2eeKeySyncInProgress = false;
  bool _e2eeKeyStorageError = false;
  bool _callInProgress = false; // guard: prevent duplicate popups

  Future<bool> Function(KeySyncApprovalRequest request)?
      onKeySyncApprovalRequested;

  @visibleForTesting
  void Function(String userId, Map<String, dynamic> payload)?
      debugKeySyncSignalObserver;

  @visibleForTesting
  Duration debugKeySyncRequestTtl = const Duration(minutes: 2);

  @visibleForTesting
  Duration debugKeySyncPromptCooldown = const Duration(minutes: 1);

  bool isMessageDecrypting(String messageId) =>
      _decryptingMessageIds.contains(messageId);
  bool isMessageDecryptionFailed(String messageId) =>
      _failedDecryptMessageIds.contains(messageId);
  bool get hasMissingServerE2eeKey => _hasMissingServerE2eeKey;
  bool get e2eeKeySyncInProgress => _e2eeKeySyncInProgress;
  bool get e2eeKeyStorageError => _e2eeKeyStorageError;
  String? get ownKeySyncFingerprint => _ownKeySyncFingerprint;

  KeySyncApprovalRequest? get pendingKeySyncRequest {
    final req = _pendingKeySyncRequest;
    if (req != null && req.isExpired) {
      _pendingKeySyncRequest = null;
      return null;
    }
    return req;
  }

  @visibleForTesting
  Future<void> debugHandleKeySyncFrame(StompFrame frame) =>
      _handleKeySyncFrame(frame);

  @visibleForTesting
  void debugSeedPendingKeySyncRequest(KeySyncApprovalRequest? request) {
    _pendingKeySyncRequest = request;
  }

  void _setE2eeKeyStorageError(E2eeKeyStorageException error) {
    _e2eeKeyStorageError = true;
    _errorMessage = error.message;
  }

  /// Retries reading or writing the E2EE identity keyring after a storage
  /// error without generating or uploading a replacement key.
  Future<bool> retryE2eeKeyStorage(AuthProvider authProvider) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return false;
    E2eeService.instance.clearMemoryCaches();
    try {
      await E2eeService.instance.ensureIdentityKeyUploaded(authProvider);
      if (_validCacheUserId(authProvider) != expectedUserId) return false;
      _e2eeKeyStorageError = false;
      _errorMessage = null;
      await _refreshMissingServerKeyStatus(authProvider, forceRefresh: true);
      notifyListeners();
      unawaited(retryDecryptPendingMessages(authProvider));
      return true;
    } on E2eeKeyStorageException catch (e) {
      _setE2eeKeyStorageError(e);
      notifyListeners();
      return false;
    }
  }

  @visibleForTesting
  void debugSeedActiveMessages(
    String conversationId,
    List<MessageResponse> messages,
  ) {
    _activeConversationId = conversationId;
    _currentMessages = List<MessageResponse>.from(messages);
  }

  @visibleForTesting
  List<MessageResponse> debugMergeMessages(
    List<MessageResponse> cached,
    List<MessageResponse> server,
  ) =>
      _mergeMessages(cached, server);
  bool _activeCallOnAnotherDevice = false;
  AuthProvider? _authProviderRef;
  String? _sessionUserId;
  int _sessionEpoch = 0;

  /// Keeps in-memory conversation/call/presence state strictly scoped to the
  /// active user. Clears state synchronously (without notifying during build)
  /// whenever the user logs out or switches to another account.
  void syncAuthSession(AuthProvider authProvider) {
    final normalized = authProvider.currentUserId?.trim();
    final nextUserId =
        (normalized == null || normalized.isEmpty) ? null : normalized;
    if (nextUserId == _sessionUserId) {
      if (nextUserId != null) {
        _authProviderRef = authProvider;
      }
      return;
    }

    final previous = _sessionUserId;
    _sessionUserId = nextUserId;
    if (previous != null) {
      resetForAccountSwitch(notify: false);
    }
    _authProviderRef = nextUserId != null ? authProvider : null;
  }

  /// Set by HomeScreen after STOMP connects. Exposes the signaling service to
  /// the UI so the call buttons in ConversationPage can use it.
  CallSignalingService get callSignaling {
    _callSignaling ??= CallSignalingService(
      stomp: _stompService,
      localUserId: authProviderUserId ?? '',
      iceServersProvider: _iceServersProvider,
    );
    unawaited(_iceServersProvider.warm());
    return _callSignaling!;
  }

  IceServersProvider get iceServersProvider => _iceServersProvider;

  /// Callback set by HomeScreen to show the incoming call overlay.

  static const Duration _timeout = Duration(seconds: 15);
  static const int _conversationPageSize = 20;
  static const int _messagePageSize = 50;

  /// The backend supports a `since=<iso timestamp>` parameter on the chat
  /// list: the server then only returns the conversations that changed after
  /// the given timestamp instead of the whole first page.
  static const bool _sendSinceParam = true;

  /// The message endpoint uses the exact `after=<sequenceId>` cursor for the
  /// offline delta sync (see ChatRepository.syncMissedMessages), so the
  /// timestamp based `since` filter is not used there - it would break the
  /// page based "load older messages" pagination.
  static const bool _sendSinceParamForMessages = false;

  /// Safety margin for the `since` filter: the client clock and the server
  /// clock are not guaranteed to be in sync, so a small overlap is added to
  /// make sure nothing is missed.
  static const Duration _sinceSafetyMargin = Duration(minutes: 2);

  // ---- Conversations state ----
  List<ConversationResponse> _conversations = [];
  List<ConversationResponse> _pendingRequests = [];
  bool _isLoading = false;
  bool _isLoadingMoreConversations = false;
  bool _isFetchingConversations = false;
  bool _hasMoreConversations = true;
  int _conversationPage = 0;

  // ---- Messages state (newest first) ----
  List<MessageResponse> _currentMessages = [];
  bool _isLoadingMessages = false;
  bool _isLoadingMoreMessages = false;
  bool _hasMoreMessages = true;
  int _messagePage = 0;
  String? _activeConversationId; // guards against stale responses
  String? _lastMarkedReadId;
  String? _unreadDividerConversationId;
  String? _firstUnreadIncomingMessageId;
  int _unreadDividerCount = 0;

  // ---- Typing state ----
  String? _activeTypingUser;
  String? _activeTypingUserId;
  Timer? _typingTimer;
  String? get activeConversationId => _activeConversationId;
  String? get activeTypingUser => _activeTypingUser;
  String? get activeTypingUserId => _activeTypingUserId;
  String? get firstUnreadIncomingMessageId =>
      _unreadDividerConversationId == _activeConversationId
      ? _firstUnreadIncomingMessageId
      : null;
  int get unreadDividerCount =>
      _unreadDividerConversationId == _activeConversationId
      ? _unreadDividerCount
      : 0;

  /// Number of accepted conversations whose latest message is unread and was
  /// sent by another user.
  int unreadConversationCount([String? userId]) {
    final myId =
        (userId ?? _authProviderRef?.currentUserId ?? authProviderUserId ?? '')
            .trim();
    if (myId.isEmpty) return 0;
    return _conversations.where((c) {
      final last = c.lastMessage;
      return last != null && !last.isRead && last.senderId != myId;
    }).length;
  }

  // ---- User Search state ----
  List<UserResponse> _searchResults = [];
  bool _isSearching = false;
  int _searchSeq = 0; // guards against out-of-order search responses

  String? _errorMessage;

  // ---- Local cache state ----
  // True while the visible data comes from the on-disk cache (offline first).
  bool _showingCachedData = false;
  // Last time the app successfully talked to the server.
  DateTime? _lastServerSyncAt;
  // Debounced writers so bursts of updates do not hammer the disk.
  Timer? _conversationCacheTimer;
  Timer? _messageCacheTimer;

  List<ConversationResponse> get conversations => _conversations;
  List<ConversationResponse> get incomingRequests => _pendingRequests;
  List<MessageResponse> get currentMessages => _currentMessages;
  bool get isLoading => _isLoading;
  bool get isLoadingMoreConversations => _isLoadingMoreConversations;
  bool get hasMoreConversations => _hasMoreConversations;
  bool get isLoadingMessages => _isLoadingMessages;
  bool get isLoadingMoreMessages => _isLoadingMoreMessages;
  bool get hasMoreMessages => _hasMoreMessages;
  List<UserResponse> get searchResults => _searchResults;
  bool get isSearching => _isSearching;
  String? get errorMessage => _errorMessage;

  /// True when the list on screen was restored from the local cache and is
  /// waiting for (or failed to reach) the server.
  bool get showingCachedData => _showingCachedData;

  /// Timestamp of the last successful server synchronisation.
  DateTime? get lastServerSyncAt => _lastServerSyncAt;

  Map<String, String> _headers(String token) => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $token',
  };

  // ---------------------------------------------------------------------------
  // 0. Local disk cache (offline-first, Telegram-style local database)
  //
  //  * Server answers are written to disk (CacheService).
  //  * On start / refresh the cached snapshot is shown instantly.
  //  * The server answer is then diffed against the snapshot and only the
  //    difference is applied, so nothing that did not change is rebuilt.
  // ---------------------------------------------------------------------------

  String? _validCacheUserId(AuthProvider authProvider) {
    final id = authProvider.currentUserId?.trim();
    return (id == null || id.isEmpty) ? null : id;
  }

  String _cacheUserId(AuthProvider authProvider) =>
      _validCacheUserId(authProvider) ?? '';

  /// Loads the conversation list from disk and shows it immediately.
  /// Returns true when cached data was applied.
  Future<bool> hydrateFromCache(AuthProvider authProvider) async {
    if (_conversations.isNotEmpty) return false; // live data already wins
    final userId = _validCacheUserId(authProvider);
    if (userId == null) return false;
    final epoch = _sessionEpoch;

    final cached = await CacheService.loadConversations(userId);
    if (epoch != _sessionEpoch || _validCacheUserId(authProvider) != userId) {
      return false;
    }
    if (cached == null || cached.items.isEmpty) return false;

    _conversations = cached.items;
    _lastServerSyncAt = cached.savedAt;
    _showingCachedData = true;
    _authProviderRef = authProvider;
    notifyListeners();
    unawaited(_decryptConversationLastMessages(authProvider));
    return true;
  }

  /// Drops everything that is currently in memory and on disk for the given
  /// account. Used by "Clear local cache" in the settings.
  Future<void> clearLocalCache(AuthProvider authProvider) async {
    final userId = _cacheUserId(authProvider);
    _conversationCacheTimer?.cancel();
    _messageCacheTimer?.cancel();
    if (userId.isNotEmpty) {
      await CacheService.clearUser(userId);
    }

    _conversations = [];
    _currentMessages = [];
    _conversationPage = 0;
    _messagePage = 0;
    _hasMoreConversations = true;
    _hasMoreMessages = true;
    _showingCachedData = false;
    _lastServerSyncAt = null;
    notifyListeners();
  }

  /// Removes the cached (and in-memory) messages of a single conversation.
  /// Used by the "Storage" screen when the user clears one chat.
  Future<void> clearConversationMessages(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    await CacheService.clearConversationCache(
      _cacheUserId(authProvider),
      conversationId,
    );

    if (_activeConversationId == conversationId) {
      _messageCacheTimer?.cancel();
      _currentMessages = [];
      _messagePage = 0;
      _hasMoreMessages = true;
      notifyListeners();
    }
  }

  /// Merges the server answer into the cached conversation list.
  ///
  /// * Conversations returned by the server replace the cached copy (newest
  ///   information wins).
  /// * Cached conversations the server did not mention are kept, so opening
  ///   the app offline still shows the whole list.
  /// * The result is sorted by "last activity", newest first.
  List<ConversationResponse> _mergeConversations(
    List<ConversationResponse> cached,
    List<ConversationResponse> server,
  ) {
    final serverIds = server.map((c) => c.id).toSet();

    final byId = <String, ConversationResponse>{
      for (final c in cached) c.id: c,
    };
    for (final s in server) {
      byId[s.id] = s;
    }

    final merged = byId.values.toList()
      ..sort((a, b) => _activityTime(b).compareTo(_activityTime(a)));

    // Drop cached conversations that are too old to be relevant anymore.
    // Conversations coming from the server are always kept.
    final cutoff = DateTime.now().subtract(CacheService.cacheTtl);
    return merged
        .where(
          (c) => serverIds.contains(c.id) || _activityTime(c).isAfter(cutoff),
        )
        .toList();
  }

  /// Merges the server messages into the cached ones.
  /// Server messages win, cached messages that the server did not send yet
  /// (older history, offline messages) are kept.
  List<MessageResponse> _mergeMessages(
    List<MessageResponse> cached,
    List<MessageResponse> server,
  ) {
    final serverIds = server.map((m) => m.id).toSet();

    final byId = <String, MessageResponse>{for (final m in cached) m.id: m};
    for (final s in server) {
      final existing = byId[s.id];
      if (existing != null &&
          s.decryptedContent == null &&
          existing.decryptedContent != null &&
          existing.content == s.content) {
        byId[s.id] = s.copyWith(decryptedContent: existing.decryptedContent);
      } else {
        byId[s.id] = s;
      }
    }

    final merged = byId.values.toList()
      ..sort((a, b) => _messageTime(b).compareTo(_messageTime(a)));

    final cutoff = DateTime.now().subtract(CacheService.cacheTtl);
    return merged
        .where(
          (m) => serverIds.contains(m.id) || _messageTime(m).isAfter(cutoff),
        )
        .toList();
  }

  DateTime _activityTime(ConversationResponse c) =>
      c.lastMessageAt ?? c.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  DateTime _messageTime(MessageResponse m) =>
      m.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  /// Writes the conversation list to disk (debounced).
  void _scheduleConversationCacheSave(AuthProvider authProvider) {
    final userId = _validCacheUserId(authProvider);
    if (userId == null) return;
    final epoch = _sessionEpoch;
    _conversationCacheTimer?.cancel();
    _conversationCacheTimer = Timer(const Duration(milliseconds: 400), () {
      if (epoch != _sessionEpoch || _validCacheUserId(authProvider) != userId) {
        return;
      }
      CacheService.saveConversations(userId, List.of(_conversations));
    });
  }

  /// Writes the messages of the active conversation to disk (debounced).
  void _scheduleMessageCacheSave(
    AuthProvider authProvider,
    String conversationId,
  ) {
    final userId = _validCacheUserId(authProvider);
    if (userId == null) return;
    final epoch = _sessionEpoch;
    _messageCacheTimer?.cancel();
    _messageCacheTimer = Timer(const Duration(milliseconds: 400), () {
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != userId ||
          _activeConversationId != conversationId) {
        return;
      }
      CacheService.saveMessages(
        userId,
        conversationId,
        _currentMessages
            .where((m) => m.sendStatus == MessageSendStatus.sent)
            .toList(),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 0. WebSocket Initialization & Realtime hooks
  // ---------------------------------------------------------------------------

  bool _isE2eeDecryptableType(MessageType type) =>
      type == MessageType.TEXT ||
      type == MessageType.IMAGE ||
      type == MessageType.VIDEO;

  Future<void> _decryptConversationLastMessages(
    AuthProvider authProvider,
  ) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    bool anyUpdated = false;
    final snapshot = List<ConversationResponse>.from(_conversations);
    for (final conv in snapshot) {
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return;
      }
      final last = conv.lastMessage;
      if (last == null || !last.isEncrypted || last.decryptedContent != null) {
        continue;
      }
      final MessageResponse decrypted;
      try {
        decrypted = await E2eeService.instance.decryptMessage(
          authProvider,
          last,
          conversation: conv,
        );
      } on E2eeKeyStorageException catch (e) {
        _setE2eeKeyStorageError(e);
        notifyListeners();
        return;
      }
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return;
      }
      if (decrypted.decryptedContent != null) {
        final idx = _conversations.indexWhere((c) => c.id == conv.id);
        if (idx != -1 && _conversations[idx].lastMessage?.id == last.id) {
          _conversations[idx] = _conversations[idx].copyWith(
            lastMessage: decrypted,
          );
          anyUpdated = true;
        }
      }
    }
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return;
    }
    if (anyUpdated) {
      _scheduleConversationCacheSave(authProvider);
      notifyListeners();
    }
  }

  Future<bool> _refreshMissingServerKeyStatus(
    AuthProvider authProvider, {
    bool forceRefresh = false,
  }) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return false;
    final epoch = _sessionEpoch;
    try {
      final status = await E2eeService.instance.getServerKeySyncStatus(
        authProvider,
        forceRefresh: forceRefresh,
      );
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return false;
      }
      if (_hasMissingServerE2eeKey != status.hasMissingServerKey) {
        _hasMissingServerE2eeKey = status.hasMissingServerKey;
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _decryptCurrentMessages(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    if (_activeConversationId != conversationId || _currentMessages.isEmpty) {
      return;
    }
    final conv = _conversations
        .where((c) => c.id == conversationId)
        .firstOrNull;
    bool anyUpdated = false;
    bool anyFailed = false;
    bool stateChanged = false;
    final snapshot = List<MessageResponse>.from(_currentMessages);
    final pendingTargets = snapshot
        .where(
          (m) =>
              m.isEncrypted &&
              m.decryptedContent == null &&
              _isE2eeDecryptableType(m.type),
        )
        .toList();
    if (pendingTargets.isEmpty) return;

    for (final msg in pendingTargets) {
      if (_failedDecryptMessageIds.remove(msg.id) |
          _decryptingMessageIds.add(msg.id)) {
        stateChanged = true;
      }
    }
    if (stateChanged) {
      notifyListeners();
      stateChanged = false;
    }

    for (final msg in pendingTargets) {
      try {
        final decrypted = await E2eeService.instance.decryptMessage(
          authProvider,
          msg,
          conversation: conv,
        );
        if (epoch != _sessionEpoch ||
            _validCacheUserId(authProvider) != expectedUserId ||
            _activeConversationId != conversationId) {
          return;
        }
        _decryptingMessageIds.remove(msg.id);
        if (decrypted.decryptedContent != null) {
          _failedDecryptMessageIds.remove(msg.id);
          final idx = _currentMessages.indexWhere((m) => m.id == msg.id);
          if (idx != -1) {
            _currentMessages[idx] = decrypted;
            anyUpdated = true;
          }
          stateChanged = true;
        } else {
          _failedDecryptMessageIds.add(msg.id);
          anyFailed = true;
          stateChanged = true;
        }
      } on E2eeKeyStorageException catch (e) {
        _decryptingMessageIds.remove(msg.id);
        _setE2eeKeyStorageError(e);
        notifyListeners();
        return;
      } catch (_) {
        _decryptingMessageIds.remove(msg.id);
        _failedDecryptMessageIds.add(msg.id);
        anyFailed = true;
        stateChanged = true;
      }
    }
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId ||
        _activeConversationId != conversationId) {
      return;
    }
    if (anyUpdated) {
      _scheduleMessageCacheSave(authProvider, conversationId);
    }
    if (anyFailed) {
      if (await _refreshMissingServerKeyStatus(
        authProvider,
        forceRefresh: true,
      )) {
        stateChanged = true;
      }
    } else if (_hasMissingServerE2eeKey) {
      if (await _refreshMissingServerKeyStatus(authProvider)) {
        stateChanged = true;
      }
    }
    if (anyUpdated || anyFailed || stateChanged) {
      notifyListeners();
    }
  }

  Future<void> _decryptSingleMessageAndApply(
    AuthProvider authProvider,
    MessageResponse msg,
  ) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    if (!msg.isEncrypted || msg.decryptedContent != null) return;
    if (_isE2eeDecryptableType(msg.type)) {
      final changedBefore = _failedDecryptMessageIds.remove(msg.id) |
          _decryptingMessageIds.add(msg.id);
      if (changedBefore) {
        notifyListeners();
      }
    }
    final conv = _conversations
        .where((c) => c.id == msg.conversationId)
        .firstOrNull;
    final MessageResponse decrypted;
    try {
      decrypted = await E2eeService.instance.decryptMessage(
        authProvider,
        msg,
        conversation: conv,
      );
    } on E2eeKeyStorageException catch (e) {
      _decryptingMessageIds.remove(msg.id);
      _setE2eeKeyStorageError(e);
      notifyListeners();
      return;
    }
    _decryptingMessageIds.remove(msg.id);
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return;
    }
    if (decrypted.decryptedContent == null) {
      if (_isE2eeDecryptableType(msg.type)) {
        _failedDecryptMessageIds.add(msg.id);
        await _refreshMissingServerKeyStatus(authProvider, forceRefresh: true);
        notifyListeners();
      }
      return;
    }

    _failedDecryptMessageIds.remove(msg.id);
    bool changed = false;
    if (_activeConversationId == msg.conversationId) {
      final idx = _currentMessages.indexWhere((m) => m.id == msg.id);
      if (idx != -1) {
        _currentMessages[idx] = decrypted;
        changed = true;
      }
    }
    final chatIdx = _conversations.indexWhere(
      (c) => c.id == msg.conversationId,
    );
    if (chatIdx != -1 && _conversations[chatIdx].lastMessage?.id == msg.id) {
      _conversations[chatIdx] = _conversations[chatIdx].copyWith(
        lastMessage: decrypted,
      );
      changed = true;
    }
    if (changed || _decryptingMessageIds.isEmpty) notifyListeners();
  }

  void _sendKeySyncSignal(String userId, Map<String, dynamic> payload) {
    debugKeySyncSignalObserver?.call(userId, payload);
    _stompService.sendSignal(userId, payload);
  }

  String _resolveDeviceLabel() {
    if (kIsWeb) return 'Web browser';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'Android device';
      case TargetPlatform.iOS:
        return 'iOS device';
      case TargetPlatform.macOS:
        return 'macOS device';
      case TargetPlatform.windows:
        return 'Windows device';
      case TargetPlatform.linux:
        return 'Linux device';
      case TargetPlatform.fuchsia:
        return 'Fuchsia device';
    }
  }

  Future<String?> loadOwnKeySyncFingerprint(AuthProvider authProvider) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return null;
    try {
      final fp = await E2eeService.instance.getOwnPublicKeyFingerprint(
        authProvider,
      );
      if (_validCacheUserId(authProvider) == expectedUserId &&
          fp != _ownKeySyncFingerprint) {
        _ownKeySyncFingerprint = fp;
        notifyListeners();
      }
      return fp;
    } on E2eeKeyStorageException catch (e) {
      _setE2eeKeyStorageError(e);
      notifyListeners();
      return null;
    }
  }

  Future<void> _initE2eeKeySync(AuthProvider authProvider) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    await CallDeviceIdentity.getOrCreate();
    try {
      await E2eeService.instance.ensureIdentityKeyUploaded(authProvider);
    } on E2eeKeyStorageException catch (e) {
      _setE2eeKeyStorageError(e);
      notifyListeners();
      return;
    }
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return;
    }
    _ownKeySyncFingerprint =
        await E2eeService.instance.getOwnPublicKeyFingerprint(authProvider);
    final missingChanged = await _refreshMissingServerKeyStatus(authProvider);
    if (missingChanged || _ownKeySyncFingerprint != null) {
      notifyListeners();
    }
  }

  Future<void> _requestE2eeKeySyncIfAllowed(
    AuthProvider authProvider, {
    bool force = false,
  }) async {
    if (!force) return;
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;

    final epoch = _sessionEpoch;
    final deviceId = await CallDeviceIdentity.getOrCreate();
    final fp = await E2eeService.instance.getOwnPublicKeyFingerprint(
      authProvider,
    );
    if (fp != null && _validCacheUserId(authProvider) == expectedUserId) {
      _ownKeySyncFingerprint = fp;
      notifyListeners();
    }
    final req = await E2eeService.instance.buildKeySyncRequest(
      authProvider,
      deviceId: deviceId,
      deviceName: _resolveDeviceLabel(),
    );
    if (req == null ||
        epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return;
    }
    _sendKeySyncSignal(expectedUserId, req);
  }

  Future<bool> approvePendingKeySyncRequest(
    AuthProvider authProvider, {
    KeySyncApprovalRequest? request,
  }) async {
    final target = request ?? _pendingKeySyncRequest;
    final expectedUserId = _validCacheUserId(authProvider);
    if (target == null || expectedUserId == null) return false;
    if (target.isExpired || target.requesterUserId != expectedUserId) {
      if (_pendingKeySyncRequest == target) {
        _pendingKeySyncRequest = null;
        notifyListeners();
      }
      return false;
    }
    final epoch = _sessionEpoch;
    final deviceId = await CallDeviceIdentity.getOrCreate();
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return false;
    }
    try {
      final bundle = await E2eeService.instance.approveAndBuildKeySyncBundle(
        authProvider,
        request: target,
        myDeviceId: deviceId,
      );
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId ||
          target.isExpired ||
          bundle == null) {
        return false;
      }
      _sendKeySyncSignal(expectedUserId, bundle);
      if (_pendingKeySyncRequest == target) {
        _pendingKeySyncRequest = null;
        notifyListeners();
      }
      return true;
    } on E2eeKeyStorageException catch (e) {
      _setE2eeKeyStorageError(e);
      notifyListeners();
      return false;
    }
  }

  void denyPendingKeySyncRequest({KeySyncApprovalRequest? request}) {
    if (request == null || _pendingKeySyncRequest == request) {
      _pendingKeySyncRequest = null;
      notifyListeners();
    }
  }

  Future<void> _handleKeySyncFrame(StompFrame frame) async {
    final body = frame.body;
    if (body == null || body.isEmpty) return;

    Map<String, dynamic> decoded;
    try {
      final raw = jsonDecode(body);
      if (raw is! Map) return;
      decoded = Map<String, dynamic>.from(raw);
    } catch (_) {
      return;
    }

    final type = decoded['type']?.toString().toUpperCase() ?? '';
    if (type != 'E2EE_KEY_SYNC_REQUEST' && type != 'E2EE_KEY_SYNC_BUNDLE') {
      return;
    }

    final auth = _authProviderRef;
    if (auth == null) return;
    final expectedUserId = _validCacheUserId(auth);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;

    final deviceId = await CallDeviceIdentity.getOrCreate();
    if (epoch != _sessionEpoch || _validCacheUserId(auth) != expectedUserId) {
      return;
    }

    if (type == 'E2EE_KEY_SYNC_REQUEST') {
      final req = await E2eeService.instance.parseKeySyncRequest(
        auth,
        decoded,
        myDeviceId: deviceId,
        ttl: debugKeySyncRequestTtl,
      );
      if (req == null ||
          epoch != _sessionEpoch ||
          _validCacheUserId(auth) != expectedUserId) {
        return;
      }

      final now = DateTime.now();
      if (_lastIncomingKeySyncPromptAt != null &&
          now.difference(_lastIncomingKeySyncPromptAt!) <
              debugKeySyncPromptCooldown) {
        return;
      }
      _lastIncomingKeySyncPromptAt = now;
      _pendingKeySyncRequest = req;
      notifyListeners();

      final handler = onKeySyncApprovalRequested;
      if (handler != null) {
        bool approved = false;
        try {
          approved = await handler(req);
        } catch (_) {
          approved = false;
        }
        if (epoch != _sessionEpoch ||
            _validCacheUserId(auth) != expectedUserId) {
          return;
        }
        if (approved && !req.isExpired) {
          await approvePendingKeySyncRequest(auth, request: req);
        } else {
          denyPendingKeySyncRequest(request: req);
        }
      }
      return;
    }

    final ({bool keysImported, Map<String, dynamic>? replyPayload}) result;
    try {
      result = await E2eeService.instance.handleKeySyncSignal(
        auth,
        decoded,
        myDeviceId: deviceId,
      );
    } on E2eeKeyStorageException catch (e) {
      _setE2eeKeyStorageError(e);
      notifyListeners();
      return;
    }
    if (epoch != _sessionEpoch || _validCacheUserId(auth) != expectedUserId) {
      return;
    }

    final reply = result.replyPayload;
    if (reply != null) {
      _sendKeySyncSignal(expectedUserId, reply);
    }
    if (result.keysImported) {
      await _refreshMissingServerKeyStatus(auth, forceRefresh: true);
      unawaited(retryDecryptPendingMessages(auth));
    }
  }

  /// Re-attempts decryption for any encrypted messages in memory that are
  /// still locked (e.g. immediately after receiving synced keys from a sibling
  /// device over STOMP).
  Future<void> retryDecryptPendingMessages(AuthProvider authProvider) async {
    if (_retryingPendingDecrypt) return;
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    _retryingPendingDecrypt = true;
    try {
      bool anyConvUpdated = false;
      bool anyMsgUpdated = false;
      bool stateChanged = false;

      final convSnapshot = List<ConversationResponse>.from(_conversations);
      for (final conv in convSnapshot) {
        if (epoch != _sessionEpoch ||
            _validCacheUserId(authProvider) != expectedUserId) {
          return;
        }
        final last = conv.lastMessage;
        if (last == null ||
            !last.isEncrypted ||
            !_isE2eeDecryptableType(last.type) ||
            last.decryptedContent != null) {
          continue;
        }
        final MessageResponse decrypted;
        try {
          decrypted = await E2eeService.instance.decryptMessage(
            authProvider,
            last,
            conversation: conv,
          );
        } on E2eeKeyStorageException catch (e) {
          _setE2eeKeyStorageError(e);
          notifyListeners();
          return;
        }
        if (epoch != _sessionEpoch ||
            _validCacheUserId(authProvider) != expectedUserId) {
          return;
        }
        if (decrypted.decryptedContent != null) {
          final idx = _conversations.indexWhere((c) => c.id == conv.id);
          if (idx != -1 && _conversations[idx].lastMessage?.id == last.id) {
            _conversations[idx] = _conversations[idx].copyWith(
              lastMessage: decrypted,
            );
            anyConvUpdated = true;
          }
        }
      }

      final activeConvId = _activeConversationId;
      if (activeConvId != null && _currentMessages.isNotEmpty) {
        final activeConv = _conversations
            .where((c) => c.id == activeConvId)
            .firstOrNull;
        final msgSnapshot = List<MessageResponse>.from(_currentMessages)
            .where(
              (msg) =>
                  msg.isEncrypted &&
                  _isE2eeDecryptableType(msg.type) &&
                  msg.decryptedContent == null,
            )
            .toList();
        for (final msg in msgSnapshot) {
          if (_failedDecryptMessageIds.remove(msg.id) |
              _decryptingMessageIds.add(msg.id)) {
            stateChanged = true;
          }
        }
        if (stateChanged && epoch == _sessionEpoch) {
          notifyListeners();
          stateChanged = false;
        }
        for (final msg in msgSnapshot) {
          if (epoch != _sessionEpoch ||
              _validCacheUserId(authProvider) != expectedUserId ||
              _activeConversationId != activeConvId) {
            break;
          }
          final MessageResponse decrypted;
          try {
            decrypted = await E2eeService.instance.decryptMessage(
              authProvider,
              msg,
              conversation: activeConv,
            );
          } on E2eeKeyStorageException catch (e) {
            _decryptingMessageIds.remove(msg.id);
            _setE2eeKeyStorageError(e);
            notifyListeners();
            return;
          }
          if (epoch != _sessionEpoch ||
              _validCacheUserId(authProvider) != expectedUserId ||
              _activeConversationId != activeConvId) {
            break;
          }
          _decryptingMessageIds.remove(msg.id);
          if (decrypted.decryptedContent != null) {
            _failedDecryptMessageIds.remove(msg.id);
            final idx = _currentMessages.indexWhere((m) => m.id == msg.id);
            if (idx != -1) {
              _currentMessages[idx] = decrypted;
              anyMsgUpdated = true;
            }
            stateChanged = true;
          } else {
            _failedDecryptMessageIds.add(msg.id);
            stateChanged = true;
          }
        }
      }

      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return;
      }
      if (await _refreshMissingServerKeyStatus(
        authProvider,
        forceRefresh: _failedDecryptMessageIds.isNotEmpty,
      )) {
        stateChanged = true;
      }
      if (anyConvUpdated) {
        _scheduleConversationCacheSave(authProvider);
      }
      if (anyMsgUpdated &&
          activeConvId != null &&
          _activeConversationId == activeConvId) {
        _scheduleMessageCacheSave(authProvider, activeConvId);
      }
      if (anyConvUpdated || anyMsgUpdated || stateChanged) {
        notifyListeners();
      }
    } finally {
      _retryingPendingDecrypt = false;
    }
  }

  /// Explicitly restores keys from another signed-in device on user action.
  Future<bool> requestKeySyncFromOtherDevice(AuthProvider authProvider) =>
      retryDecryptMessage(authProvider, requestKeySync: true);

  /// Requests key sync from sibling devices (when [requestKeySync] is true)
  /// and retries decrypting pending messages (optionally focused on [messageId]).
  Future<bool> retryDecryptMessage(
    AuthProvider authProvider, {
    String? messageId,
    bool requestKeySync = true,
  }) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return false;
    final epoch = _sessionEpoch;
    _e2eeKeySyncInProgress = true;
    if (messageId != null && messageId.isNotEmpty) {
      _failedDecryptMessageIds.remove(messageId);
      _decryptingMessageIds.add(messageId);
    }
    notifyListeners();

    try {
      await E2eeService.instance.ensureIdentityKeyUploaded(authProvider);
      if (requestKeySync) {
        await _requestE2eeKeySyncIfAllowed(authProvider, force: true);
      }
      await retryDecryptPendingMessages(authProvider);
      await _refreshMissingServerKeyStatus(authProvider, forceRefresh: true);
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return false;
      }
      if (messageId == null || messageId.isEmpty) {
        return true;
      }
      final updated =
          _currentMessages.where((m) => m.id == messageId).firstOrNull;
      return updated?.decryptedContent != null;
    } on E2eeKeyStorageException catch (e) {
      _setE2eeKeyStorageError(e);
      return false;
    } finally {
      if (messageId != null && messageId.isNotEmpty) {
        _decryptingMessageIds.remove(messageId);
      }
      _e2eeKeySyncInProgress = false;
      notifyListeners();
    }
  }

  /// Switches the server's active public key back to this device's key so all
  /// new incoming messages are encrypted for this device.
  Future<bool> activateCurrentDeviceE2eeKey(AuthProvider authProvider) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return false;
    _e2eeKeySyncInProgress = true;
    notifyListeners();
    try {
      final ok =
          await E2eeService.instance.reclaimActiveKeyOnServer(authProvider);
      _hasMissingServerE2eeKey = !ok;
      if (ok) {
        await retryDecryptPendingMessages(authProvider);
      }
      return ok;
    } on E2eeKeyStorageException catch (e) {
      _setE2eeKeyStorageError(e);
      return false;
    } finally {
      _e2eeKeySyncInProgress = false;
      notifyListeners();
    }
  }

  void initSocket(AuthProvider authProvider) {
    _authProviderRef = authProvider;
    authProviderUserId = authProvider.currentUserId;
    _iceServersProvider.setAuthorizedRequest(authProvider.authorizedRequest);
    unawaited(_iceServersProvider.warm());
    _stompService.connect(
      authProvider,
      onMessageReceived: (message) {
        handleIncomingPrivateMessage(authProvider, message);
      },
      onTypingReceived: (typingData) {},
    );
    // Cancel any previous subscription before creating a new one so
    // reconnections don't stack duplicate listeners (the call-loop bug).
    _incomingCallSub?.cancel();
    _callWaitingSub?.cancel();
    _callBusySub?.cancel();
    _callSyncSub?.cancel();
    _callCollisionSub?.cancel();
    _cancelRingingSub?.cancel();
    _callEndedSub?.cancel();
    _takeoverRequestSub?.cancel();
    callSignaling.listenForIncoming();

    _incomingCallSub = callSignaling.onIncomingCall.stream.listen((offer) {
      final isGroup =
          offer['isGroup'] == true ||
          offer['isGroup']?.toString() == 'true' ||
          offer['type']?.toString().toUpperCase() == 'GROUP_CALL_STARTED';

      if (isGroup) {
        handleGroupCallSignal(offer);
        if (offer['type']?.toString().toUpperCase() == 'GROUP_CALL_STARTED') {
          final callerId = (offer['fromUserId'] ?? offer['callerUserId'])
              ?.toString();
          if (callerId != null && callerId == authProviderUserId) {
            return;
          }
          if (!_callInProgress) {
            _callInProgress = true;
            onIncomingCall?.call(offer);
          }
        }
      } else {
        if (_callInProgress) return;
        _callInProgress = true;
        onIncomingCall?.call(offer);
      }
    });

    _callEndedSub = callSignaling.onCallEnded.stream.listen((_) {
      markCallEnded();
    });

    _callWaitingSub = callSignaling.onCallWaiting.stream.listen((offer) {
      onCallWaiting?.call(offer);
    });
    _callBusySub = callSignaling.onCallBusy.stream.listen((data) {
      onCallBusy?.call(data);
    });
    _callSyncSub = callSignaling.onCallStateSync.stream.listen((data) {
      if (data['state']?.toString().toUpperCase() == 'ACTIVE') {
        _activeCallOnAnotherDevice = true;
        onActiveCallOnAnotherDevice?.call();
        notifyListeners();
      } else if (data['state']?.toString().toUpperCase() == 'ENDED') {
        _activeCallOnAnotherDevice = false;
        notifyListeners();
      }
    });
    _callCollisionSub = callSignaling.onCallCollision.stream.listen((offer) {
      onIncomingCall?.call(offer);
    });
    _cancelRingingSub = callSignaling.onCancelRinging.stream.listen((_) {
      onCancelRinging?.call();
      markCallEnded();
    });
    _takeoverRequestSub = callSignaling.onTakeoverRequest.stream.listen((msg) {
      CallOverlayController.showTakeoverRequestDialog(msg);
    });
    if (_keySyncSignalCallback != null) {
      _stompService.unsubscribeFromSignaling(_keySyncSignalCallback!);
    }
    _keySyncSignalCallback = (frame) {
      unawaited(_handleKeySyncFrame(frame));
    };
    _stompService.subscribeToSignaling(_keySyncSignalCallback!);
    if (_stompConnectCallback != null) {
      _stompService.removeOnConnectListener(_stompConnectCallback!);
    }
    _stompConnectCallback = () {
      final auth = _authProviderRef;
      if (auth != null) {
        unawaited(_initE2eeKeySync(auth));
      }
    };
    _stompService.addOnConnectListener(_stompConnectCallback!);
  }

  /// Called by the UI when a call is fully dismissed (answered, rejected, or ended).
  void markCallEnded() {
    _callInProgress = false;
    _activeCallOnAnotherDevice = false;
    notifyListeners();
  }

  void leaveActiveConversation(String conversationId) {
    if (_activeConversationId == conversationId) {
      _activeConversationId = null;
      _unreadDividerConversationId = null;
      _firstUnreadIncomingMessageId = null;
      _unreadDividerCount = 0;
      _typingTimer?.cancel();
      _activeTypingUser = null;
      _activeTypingUserId = null;
    }
  }

  void _applyReadReceiptsToOutgoing(
    String conversationId, {
    String? upToMessageId,
  }) {
    final myId = _authProviderRef?.currentUserId?.trim() ?? authProviderUserId ?? '';
    if (myId.isEmpty) return;

    bool changed = false;
    if (_activeConversationId == conversationId) {
      bool reachedTarget = upToMessageId == null || upToMessageId.isEmpty;
      for (int i = 0; i < _currentMessages.length; i++) {
        final m = _currentMessages[i];
        if (!reachedTarget && m.id == upToMessageId) {
          reachedTarget = true;
        }
        if (reachedTarget && m.senderId == myId && !m.isRead) {
          _currentMessages[i] = m.copyWith(isRead: true);
          changed = true;
        }
      }
    }

    final chatIdx = _conversations.indexWhere((c) => c.id == conversationId);
    if (chatIdx != -1) {
      final last = _conversations[chatIdx].lastMessage;
      if (last != null &&
          last.senderId == myId &&
          !last.isRead &&
          (upToMessageId == null ||
              upToMessageId.isEmpty ||
              last.id == upToMessageId)) {
        _conversations[chatIdx] = _conversations[chatIdx].copyWith(
          lastMessage: last.copyWith(isRead: true),
        );
        changed = true;
      }
    }

    if (changed) notifyListeners();
  }

  void _handleReadReceiptEvent(
    String conversationId,
    Map<String, dynamic> data,
  ) {
    final myId =
        _authProviderRef?.currentUserId?.trim() ?? authProviderUserId ?? '';
    final readerId =
        (data['readerId'] ?? data['userId'] ?? '').toString().trim();
    if (readerId.isNotEmpty && myId.isNotEmpty && readerId == myId) {
      return;
    }
    final messageId = data['messageId']?.toString();
    _applyReadReceiptsToOutgoing(conversationId, upToMessageId: messageId);
  }

  void subscribeToActiveConversation(String conversationId) {
    _stompService.subscribeToConversation(conversationId, (message) {
      final auth = _authProviderRef;
      final myId = auth?.currentUserId?.trim() ?? authProviderUserId ?? '';
      final cachedPlain = (auth != null && message.isEncrypted)
          ? E2eeService.instance.getCachedPlaintext(myId, message)
          : null;
      final resolvedMessage = cachedPlain != null
          ? message.copyWith(decryptedContent: cachedPlain)
          : message;

      bool isNewIncomingForActive = false;
      if (_activeConversationId == conversationId) {
        final existingIdx = _currentMessages.indexWhere(
          (m) => m.id == resolvedMessage.id,
        );
        if (existingIdx == -1) {
          _currentMessages.insert(0, resolvedMessage);
          _typingTimer?.cancel();
          _activeTypingUser = null;
          if (myId.isNotEmpty && resolvedMessage.senderId != myId) {
            isNewIncomingForActive = true;
          }
        } else {
          _currentMessages[existingIdx] = resolvedMessage;
          if (resolvedMessage.isRead &&
              myId.isNotEmpty &&
              resolvedMessage.senderId == myId) {
            _applyReadReceiptsToOutgoing(
              conversationId,
              upToMessageId: resolvedMessage.id,
            );
          }
        }
      }

      // ALWAYS update lastMessage and lastMessageAt in _conversations list in real-time!
      final idx = _conversations.indexWhere(
        (c) => c.id == resolvedMessage.conversationId,
      );
      if (idx != -1) {
        final targetChat = _conversations.removeAt(idx);
        final updatedChat = ConversationResponse(
          id: targetChat.id,
          type: targetChat.type,
          name: targetChat.name,
          description: targetChat.description,
          createdAt: targetChat.createdAt,
          lastMessageAt: resolvedMessage.createdAt ?? DateTime.now(),
          members: targetChat.members,
          lastMessage: resolvedMessage,
          status: targetChat.status,
          requesterId: targetChat.requesterId,
          backgroundTemplate: targetChat.backgroundTemplate,
        );
        _conversations.insert(0, updatedChat);
      }
      notifyListeners();

      if (auth != null &&
          resolvedMessage.isEncrypted &&
          resolvedMessage.decryptedContent == null) {
        unawaited(_decryptSingleMessageAndApply(auth, resolvedMessage));
      }
      if (auth != null && isNewIncomingForActive) {
        unawaited(markConversationRead(auth, conversationId));
      }
    });

    _stompService.subscribeToTyping(conversationId, (typingData) {
      if (_activeConversationId != conversationId) return;
      final username = typingData['username'];
      final isTyping = typingData['isTyping'] ?? false;
      final userId = typingData['userId'];

      if (userId != null &&
          authProviderUserId != null &&
          userId == authProviderUserId) {
        return;
      }

      _typingTimer?.cancel();
      if (isTyping == true &&
          username != null &&
          username.toString().isNotEmpty) {
        _activeTypingUser = username.toString();
        _activeTypingUserId = userId?.toString();
        _typingTimer = Timer(const Duration(seconds: 4), () {
          _activeTypingUser = null;
          _activeTypingUserId = null;
          notifyListeners();
        });
      } else {
        _activeTypingUser = null;
        _activeTypingUserId = null;
      }
      notifyListeners();
    });

    _stompService.subscribeToLiveLocation(
      conversationId,
      _handleLiveLocationEvent,
    );

    _stompService.subscribeToReadReceipts(
      conversationId,
      (data) => _handleReadReceiptEvent(conversationId, data),
    );
  }

  void sendTyping(String conversationId, {bool isTyping = true}) {
    _stompService.sendTypingEvent(conversationId, isTyping: isTyping);
  }

  String? authProviderUserId;

  // ---------------------------------------------------------------------------
  // 1. User Search
  // ---------------------------------------------------------------------------

  Future<List<UserResponse>> _fetchUsers(
    AuthProvider authProvider,
    String query,
  ) async {
    final response = await authProvider
        .authorizedRequest((token) async {
          return await http.get(
            Uri.parse(
              '$REST_URL/api/users/search',
            ).replace(queryParameters: {'username': query.trim()}),
            headers: _headers(token),
          );
        })
        .timeout(_timeout);

    if (response.statusCode == 200) {
      final List<dynamic> body = json.decode(response.body);
      return body.map((item) => UserResponse.fromJson(item)).toList();
    }
    return [];
  }

  Future<List<UserResponse>> searchUsersFuture(
    AuthProvider authProvider,
    String query,
  ) async {
    if (query.trim().isEmpty) return [];
    try {
      return await _fetchUsers(authProvider, query);
    } catch (e) {
      debugPrint("Error searching users: $e");
      return [];
    }
  }

  Future<void> searchUsers(AuthProvider authProvider, String query) async {
    final seq = ++_searchSeq;

    if (query.trim().isEmpty) {
      _searchResults = [];
      _isSearching = false;
      notifyListeners();
      return;
    }

    _isSearching = true;
    notifyListeners();

    List<UserResponse> results = [];
    try {
      results = await _fetchUsers(authProvider, query);
    } catch (e) {
      debugPrint("Error searching users: $e");
    }

    if (seq != _searchSeq) return;
    _searchResults = results;
    _isSearching = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 2. Conversations
  // ---------------------------------------------------------------------------

  Future<void> fetchConversations(AuthProvider authProvider) async {
    // Only one server request for the list at a time (the chat screen and the
    // home screen both ask for it on start).
    if (_isFetchingConversations) return;
    _isFetchingConversations = true;

    try {
      await _fetchConversationsInternal(authProvider);
    } finally {
      _isFetchingConversations = false;
    }
  }

  /// Fetches pending chat requests directed at the current user from the
  /// dedicated server endpoint GET /api/conversations/requests.
  Future<void> fetchPendingRequests(AuthProvider authProvider) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse(
                '$baseUrl/requests',
              ).replace(queryParameters: {'page': '0', 'size': '50'}),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return;
      }

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        List<ConversationResponse> list = [];
        if (data is Map<String, dynamic> && data.containsKey('content')) {
          list = (data['content'] as List)
              .map((e) => ConversationResponse.fromJson(e))
              .toList();
        } else if (data is List) {
          list = data.map((e) => ConversationResponse.fromJson(e)).toList();
        }
        _pendingRequests = list;
        // Subscribe to WebSocket topics for incoming request conversations
        // so the sender's first message triggers a real-time notification.
        for (final req in _pendingRequests) {
          _stompService.subscribeToConversation(req.id, (message) {
            handleIncomingPrivateMessage(authProvider, message);
          });
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('fetchPendingRequests error: $e');
    }
  }

  Future<void> _fetchConversationsInternal(AuthProvider authProvider) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;

    // 1. Offline-first: show the cached list immediately (no spinner if the
    //    cache already has something to show).
    if (_conversations.isEmpty) {
      await hydrateFromCache(authProvider);
    }
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return;
    }

    _isLoading = _conversations.isEmpty;
    _errorMessage = null;
    notifyListeners();

    try {
      // 2. Ask the server only for what we do not have yet. The `since`
      //    parameter makes the server return only the conversations that
      //    changed after the last sync; the client-side diff below still
      //    removes every unchanged item.
      final query = <String, String>{
        'page': '0',
        'size': '$_conversationPageSize',
      };
      final lastSync = _lastServerSyncAt;
      if (lastSync != null && _sendSinceParam) {
        query['since'] = DateTimeHelper.toUtcIso8601(
          lastSync.subtract(_sinceSafetyMargin),
        );
      }

      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse(baseUrl).replace(queryParameters: query),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return;
      }

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        List<ConversationResponse> serverList = [];

        if (data is Map<String, dynamic> && data.containsKey('content')) {
          final List content = data['content'] ?? [];
          serverList = content
              .map((e) => ConversationResponse.fromJson(e))
              .toList();
          _conversationPage = 0;
          _hasMoreConversations = !(data['last'] ?? true);
        } else if (data is List) {
          serverList = data
              .map((e) => ConversationResponse.fromJson(e))
              .toList();
          _hasMoreConversations = false;
        }

        // 3. Apply only the difference between cache and server.
        final merged = _mergeConversations(_conversations, serverList);
        final changed =
            merged.length != _conversations.length ||
            !_sameConversationSnapshot(merged, _conversations);
        _conversations = merged;
        _showingCachedData = false;
        _lastServerSyncAt = DateTime.now();

        if (changed) {
          _scheduleConversationCacheSave(authProvider);
        }

        // Bind real-time WebSocket subscriptions for all user conversations
        _bindAllConversationTopicSubscriptions(authProvider);

        // Also refresh the incoming requests list in the background.
        fetchPendingRequests(authProvider);

        unawaited(_decryptConversationLastMessages(authProvider));
      } else if (_conversations.isEmpty) {
        _errorMessage = "Failed to load conversations";
      }
    } on TimeoutException {
      if (epoch != _sessionEpoch) return;
      // The cached list stays on screen, we only report the problem when the
      // user would otherwise see an empty screen.
      if (_conversations.isEmpty) {
        _errorMessage = "Connection timed out. Please try again.";
      } else {
        _showingCachedData = true;
      }
    } catch (e) {
      if (epoch != _sessionEpoch) return;
      if (_conversations.isEmpty) {
        _errorMessage = "Error: $e";
      } else {
        _showingCachedData = true;
      }
    } finally {
      if (epoch == _sessionEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Cheap comparison of two conversation lists (ids + last activity).
  bool _sameConversationSnapshot(
    List<ConversationResponse> a,
    List<ConversationResponse> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
      if (a[i].lastMessageAt != b[i].lastMessageAt) return false;
    }
    return true;
  }

  void _bindAllConversationTopicSubscriptions(AuthProvider authProvider) {
    for (var convo in _conversations) {
      _stompService.subscribeToConversation(convo.id, (message) {
        handleIncomingPrivateMessage(authProvider, message);
      });

      if (convo.type == ConversationType.GROUP) {
        _stompService.subscribeToGroupCallTopic(convo.id, (frame) {
          if (frame.body == null) return;
          try {
            final msg = json.decode(frame.body!) as Map<String, dynamic>;
            msg['isGroup'] = true;
            handleGroupCallSignal(msg);
            if (msg['type']?.toString() == 'GROUP_CALL_STARTED') {
              final callerId = msg['fromUserId'] ?? msg['callerUserId'];
              if (callerId != null &&
                  callerId != authProvider.currentUserId &&
                  callerId != authProviderUserId &&
                  !_callInProgress) {
                _callInProgress = true;
                msg['fromUserId'] = callerId;
                onIncomingCall?.call(msg);
              }
            }
          } catch (e) {
            debugPrint('[GroupCall] Error handling group call frame: $e');
          }
        });
      }
    }
  }

  Future<void> loadMoreConversations(AuthProvider authProvider) async {
    if (_isLoadingMoreConversations || _isLoading || !_hasMoreConversations)
      return;
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    _isLoadingMoreConversations = true;
    notifyListeners();

    try {
      final nextPage = _conversationPage + 1;
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse(baseUrl).replace(
                queryParameters: {
                  'page': '$nextPage',
                  'size': '$_conversationPageSize',
                },
              ),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return;
      }

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final List content = data['content'] ?? [];
        _conversations = _mergeConversations(
          _conversations,
          content.map((e) => ConversationResponse.fromJson(e)).toList(),
        );
        _conversationPage = nextPage;
        _hasMoreConversations = !(data['last'] ?? true);
        _scheduleConversationCacheSave(authProvider);
        unawaited(_decryptConversationLastMessages(authProvider));
      } else {
        _errorMessage = "Failed to load more conversations";
      }
    } on TimeoutException {
      _errorMessage = "Connection timed out. Please try again.";
    } catch (e) {
      _errorMessage = "Error: $e";
    } finally {
      _isLoadingMoreConversations = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Messages
  // ---------------------------------------------------------------------------

  int? _highestSequenceId(Iterable<MessageResponse> messages) {
    int? maxSeq;
    for (final m in messages) {
      final seq = m.sequenceId;
      if (seq != null && seq > 0 && (maxSeq == null || seq > maxSeq)) {
        maxSeq = seq;
      }
    }
    return maxSeq;
  }

  List<MessageResponse> _parseMessagesResponseBody(String body) {
    final decoded = json.decode(body);
    final List content;
    if (decoded is Map<String, dynamic>) {
      content = (decoded['content'] as List?) ?? const [];
    } else if (decoded is List) {
      content = decoded;
    } else {
      return const [];
    }
    return content
        .whereType<Map>()
        .map((e) => MessageResponse.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<({bool ok, int? statusCode, List<MessageResponse> messages})>
      _fetchMessagesAfterSequence(
    AuthProvider authProvider,
    String conversationId, {
    required int afterSequenceId,
    required int epoch,
    required String expectedUserId,
  }) async {
    final collected = <MessageResponse>[];
    var cursor = afterSequenceId;

    while (true) {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse('$baseUrl/$conversationId/messages').replace(
                queryParameters: {
                  'after': '$cursor',
                  'size': '$_messagePageSize',
                },
              ),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId ||
          _activeConversationId != conversationId) {
        return (
          ok: false,
          statusCode: null,
          messages: const <MessageResponse>[],
        );
      }

      if (response.statusCode != 200) {
        return (
          ok: false,
          statusCode: response.statusCode,
          messages: const <MessageResponse>[],
        );
      }

      final page = _parseMessagesResponseBody(response.body);
      if (page.isEmpty) break;
      collected.addAll(page);

      final maxInPage = _highestSequenceId(page);
      if (page.length < _messagePageSize ||
          maxInPage == null ||
          maxInPage <= cursor) {
        break;
      }
      cursor = maxInPage;
    }

    return (ok: true, statusCode: 200, messages: collected);
  }

  /// Fetches only missed messages for [conversationId] using
  /// `GET /api/conversations/{id}/messages?after=<sequenceId>` when a local
  /// cursor is known, otherwise falls back to [fetchMessages].
  Future<void> syncConversationAfterCursor(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    if (_activeConversationId != conversationId) {
      await fetchMessages(authProvider, conversationId);
      return;
    }
    final afterSeq = _highestSequenceId(_currentMessages);
    if (afterSeq == null || afterSeq <= 0) {
      await fetchMessages(authProvider, conversationId);
      return;
    }
    final epoch = _sessionEpoch;
    try {
      final res = await _fetchMessagesAfterSequence(
        authProvider,
        conversationId,
        afterSequenceId: afterSeq,
        epoch: epoch,
        expectedUserId: expectedUserId,
      );
      if (!res.ok || res.messages.isEmpty) return;
      _currentMessages = _mergeMessages(_currentMessages, res.messages);
      _showingCachedData = false;
      _scheduleMessageCacheSave(authProvider, conversationId);
      notifyListeners();
      unawaited(_decryptCurrentMessages(authProvider, conversationId));
      unawaited(markConversationRead(authProvider, conversationId));
    } catch (e) {
      debugPrint('Delta sync after sequence failed: $e');
    }
  }

  Future<void> fetchMessages(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    if (_activeConversationId != conversationId) {
      _unreadDividerConversationId = null;
      _firstUnreadIncomingMessageId = null;
      _unreadDividerCount = 0;
      _typingTimer?.cancel();
      _activeTypingUser = null;
      _activeTypingUserId = null;
    }
    _activeConversationId = conversationId;
    _messagePage = 0;
    _hasMoreMessages = true;
    _isLoadingMessages = true;
    _lastMarkedReadId = null;
    _errorMessage = null;

    // 1. Offline-first: show the cached messages of this chat immediately.
    final cached = await CacheService.loadMessages(
      expectedUserId,
      conversationId,
    );
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId ||
        _activeConversationId != conversationId) {
      return;
    }

    if (cached != null && cached.items.isNotEmpty) {
      _currentMessages = cached.items;
      _showingCachedData = true;
      unawaited(_decryptCurrentMessages(authProvider, conversationId));
    } else {
      _currentMessages = [];
    }
    _reattachPendingForConversation(conversationId);
    notifyListeners();

    initSocket(authProvider);
    subscribeToActiveConversation(conversationId);

    try {
      // 2. When cached history carries a monotonic sequence cursor, ask the
      //    backend only for missed messages (?after=<sequenceId>). Otherwise
      //    fetch page 0 cleanly.
      final afterSeq = _highestSequenceId(_currentMessages);
      List<MessageResponse>? fetched;
      bool fetchSucceeded = false;

      if (afterSeq != null && afterSeq > 0) {
        final delta = await _fetchMessagesAfterSequence(
          authProvider,
          conversationId,
          afterSequenceId: afterSeq,
          epoch: epoch,
          expectedUserId: expectedUserId,
        );
        if (epoch != _sessionEpoch ||
            _validCacheUserId(authProvider) != expectedUserId ||
            _activeConversationId != conversationId) {
          return;
        }
        if (delta.ok) {
          fetched = delta.messages;
          fetchSucceeded = true;
        }
      }

      if (!fetchSucceeded) {
        final query = <String, String>{
          'page': '0',
          'size': '$_messagePageSize',
        };
        final since = cached == null
            ? null
            : DateTimeHelper.toUtcIso8601(cached.savedAt);
        if (since != null && _sendSinceParamForMessages) {
          query['since'] = since;
        }

        final response = await authProvider
            .authorizedRequest((token) async {
              return await http.get(
                Uri.parse(
                  '$baseUrl/$conversationId/messages',
                ).replace(queryParameters: query),
                headers: _headers(token),
              );
            })
            .timeout(_timeout);

        if (epoch != _sessionEpoch ||
            _validCacheUserId(authProvider) != expectedUserId ||
            _activeConversationId != conversationId) {
          return;
        }

        if (response.statusCode == 200) {
          final decoded = json.decode(response.body);
          fetched = _parseMessagesResponseBody(response.body);
          if (decoded is Map<String, dynamic>) {
            _hasMoreMessages = !(decoded['last'] ?? true);
          }
          fetchSucceeded = true;
        }
      }

      if (fetchSucceeded && fetched != null) {
        _currentMessages = _mergeMessages(_currentMessages, fetched);
        _showingCachedData = false;

        final myId = authProvider.currentUserId?.trim() ?? '';
        if (myId.isNotEmpty &&
            (_unreadDividerConversationId != conversationId ||
                _unreadDividerCount == 0)) {
          final unreadIncoming = _currentMessages
              .where((m) => m.senderId != myId && !m.isRead)
              .toList();
          if (unreadIncoming.isNotEmpty) {
            _unreadDividerConversationId = conversationId;
            // _currentMessages is newest-first, so .last is the oldest unread message.
            _firstUnreadIncomingMessageId = unreadIncoming.last.id;
            _unreadDividerCount = unreadIncoming.length;
          }
        }

        _scheduleMessageCacheSave(authProvider, conversationId);
        unawaited(_decryptCurrentMessages(authProvider, conversationId));
        unawaited(markConversationRead(authProvider, conversationId));
      } else if (_currentMessages.isEmpty) {
        _errorMessage = "Failed to load messages";
      }
    } on TimeoutException {
      if (_activeConversationId == conversationId) {
        if (_currentMessages.isEmpty) {
          _errorMessage = "Connection timed out. Please try again.";
        } else {
          _showingCachedData = true;
        }
      }
    } catch (e) {
      if (_activeConversationId == conversationId) {
        if (_currentMessages.isEmpty) {
          _errorMessage = "Error: $e";
        } else {
          _showingCachedData = true;
        }
      }
    } finally {
      if (_activeConversationId == conversationId) {
        _isLoadingMessages = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMoreMessages(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    if (_isLoadingMoreMessages || _isLoadingMessages || !_hasMoreMessages)
      return;
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    _isLoadingMoreMessages = true;
    notifyListeners();

    try {
      final nextPage = _messagePage + 1;
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse('$baseUrl/$conversationId/messages').replace(
                queryParameters: {
                  'page': '$nextPage',
                  'size': '$_messagePageSize',
                },
              ),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId ||
          _activeConversationId != conversationId) {
        return;
      }

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final List content = data['content'] ?? [];
        final fetched = content
            .map((e) => MessageResponse.fromJson(e))
            .toList();
        // Same merge as the first page: cached messages are kept, the server
        // wins for the messages it returned, duplicates are removed.
        _currentMessages = _mergeMessages(_currentMessages, fetched);
        _messagePage = nextPage;
        _hasMoreMessages = !(data['last'] ?? true);
        _scheduleMessageCacheSave(authProvider, conversationId);
        unawaited(_decryptCurrentMessages(authProvider, conversationId));
        unawaited(markConversationRead(authProvider, conversationId));
      } else {
        _errorMessage = "Failed to load older messages";
      }
    } on TimeoutException {
      _errorMessage = "Connection timed out. Please try again.";
    } catch (e) {
      _errorMessage = "Error: $e";
    } finally {
      if (_activeConversationId == conversationId) {
        _isLoadingMoreMessages = false;
        notifyListeners();
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 4. Send a message & upload files (with optimistic UI & retry)
  // ---------------------------------------------------------------------------

  void _reattachPendingForConversation(String conversationId) {
    final pendingForChat = _pendingPayloads.values
        .where((p) => p.conversationId == conversationId)
        .toList();
    if (pendingForChat.isEmpty) return;

    for (final p in pendingForChat) {
      if (!_currentMessages.any((m) => m.id == p.tempId)) {
        _currentMessages.insert(0, p.snapshot);
      }
    }
    _currentMessages.sort((a, b) => _messageTime(b).compareTo(_messageTime(a)));
  }

  String _ensureOptimisticMessage({
    required AuthProvider authProvider,
    required String conversationId,
    required String content,
    required MessageType type,
    String? existingTempId,
    List<int>? bytes,
    String? fileName,
    File? file,
    MessageType? overrideType,
    String? callbackData,
    MessageMetadata? metadata,
    bool forceE2eeEncrypt = false,
  }) {
    final tempId = existingTempId ?? 'local_${const Uuid().v4()}';
    final myId = authProvider.currentUserId?.trim() ?? authProviderUserId ?? '';
    final myName = authProvider.currentUser?.username ?? '';

    final existingIdx = _currentMessages.indexWhere((m) => m.id == tempId);
    final optimistic = existingIdx != -1
        ? _currentMessages[existingIdx].copyWith(
            sendStatus: MessageSendStatus.sending,
            clearSendError: true,
          )
        : MessageResponse(
            id: tempId,
            conversationId: conversationId,
            senderId: myId,
            senderUsername: myName,
            type: type,
            content: content,
            isRead: false,
            createdAt: DateTime.now(),
            sendStatus: MessageSendStatus.sending,
            clientKey: tempId,
          );

    if (existingIdx != -1) {
      _currentMessages[existingIdx] = optimistic;
    } else if (_activeConversationId == conversationId) {
      _currentMessages.insert(0, optimistic);
    }

    final existingPayload = _pendingPayloads[tempId];
    _pendingPayloads[tempId] = _PendingOutgoingPayload(
      tempId: tempId,
      conversationId: conversationId,
      content: existingPayload?.content ?? content,
      type: existingPayload?.type ?? type,
      bytes: existingPayload?.bytes ?? bytes,
      fileName: existingPayload?.fileName ?? fileName,
      file: existingPayload?.file ?? file,
      overrideType: existingPayload?.overrideType ?? overrideType,
      callbackData: existingPayload?.callbackData ?? callbackData,
      metadata: existingPayload?.metadata ?? metadata,
      forceE2eeEncrypt:
          (existingPayload?.forceE2eeEncrypt ?? false) || forceE2eeEncrypt,
      snapshot: optimistic,
    );

    notifyListeners();
    return tempId;
  }

  void _markOptimisticFailed(String tempId, String errorMsg) {
    final idx = _currentMessages.indexWhere((m) => m.id == tempId);
    if (idx != -1) {
      final failedMsg = _currentMessages[idx].copyWith(
        sendStatus: MessageSendStatus.failed,
        sendError: errorMsg,
      );
      _currentMessages[idx] = failedMsg;
      final pending = _pendingPayloads[tempId];
      if (pending != null) {
        pending.snapshot = failedMsg;
      }
    } else {
      final pending = _pendingPayloads[tempId];
      if (pending != null) {
        pending.snapshot = pending.snapshot.copyWith(
          sendStatus: MessageSendStatus.failed,
          sendError: errorMsg,
        );
      }
    }
    notifyListeners();
  }

  void removeFailedMessage(String messageId) {
    _pendingPayloads.remove(messageId);
    _currentMessages.removeWhere((m) => m.id == messageId);
    notifyListeners();
  }

  Future<bool> retrySendMessage(
    AuthProvider authProvider,
    String messageId,
  ) async {
    final pending = _pendingPayloads[messageId];
    if (pending == null) return false;

    if (pending.file != null) {
      final mediaType = pending.overrideType ?? pending.type;
      if (mediaType == MessageType.IMAGE || mediaType == MessageType.VIDEO) {
        return await uploadAndSendEncryptedMedia(
          authProvider,
          pending.conversationId,
          pending.file!,
          mediaType: mediaType,
          existingTempId: messageId,
        );
      }
      return await uploadResumableMedia(
        authProvider,
        pending.conversationId,
        pending.file!,
        overrideType: pending.overrideType,
        existingTempId: messageId,
      );
    }

    if (pending.bytes != null && pending.fileName != null) {
      final mediaType = pending.overrideType ?? pending.type;
      if (mediaType == MessageType.IMAGE || mediaType == MessageType.VIDEO) {
        return await uploadAndSendEncryptedMediaBytes(
          authProvider,
          pending.conversationId,
          Uint8List.fromList(pending.bytes!),
          pending.fileName!,
          mediaType: mediaType,
          existingTempId: messageId,
        );
      }
      return await uploadAndSendMessage(
        authProvider,
        pending.conversationId,
        pending.bytes!,
        pending.fileName!,
        overrideType: pending.overrideType,
        existingTempId: messageId,
      );
    }

    return await sendMessage(
      authProvider,
      pending.conversationId,
      pending.content,
      type: pending.type,
      existingTempId: messageId,
      callbackData: pending.callbackData,
      metadata: pending.metadata,
      forceE2eeEncrypt: pending.forceE2eeEncrypt,
    );
  }

  Future<ConversationResponse?> _resolveConversationForSend(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    final cached =
        _conversations.where((c) => c.id == conversationId).firstOrNull;
    if (cached != null) return cached;

    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return null;
    final epoch = _sessionEpoch;

    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse('$baseUrl/$conversationId'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return null;
      }
      if (response.statusCode == 200 && response.body.trim().isNotEmpty) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final conv = ConversationResponse.fromJson(decoded);
          if (conv.id.isNotEmpty) {
            final idx = _conversations.indexWhere((c) => c.id == conv.id);
            if (idx == -1) {
              _conversations.add(conv);
            } else {
              _conversations[idx] = conv;
            }
            return conv;
          }
        }
      }
    } catch (_) {}

    await fetchConversations(authProvider);
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return null;
    }
    return _conversations.where((c) => c.id == conversationId).firstOrNull;
  }

  String? _parseE2eeRequiredReason(http.Response response) {
    if (response.statusCode != 400) return null;
    final raw = response.body.trim();
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map &&
          decoded['error']?.toString().toUpperCase() == 'E2EE_REQUIRED') {
        return 'Encryption required - message not sent';
      }
    } catch (_) {}
    return null;
  }

  Future<bool> sendMessage(
    AuthProvider authProvider,
    String conversationId,
    String content, {
    MessageType type = MessageType.TEXT,
    String? existingTempId,
    String? callbackData,
    MessageMetadata? metadata,
    bool forceE2eeEncrypt = false,
  }) async {
    _errorMessage = null;
    _authProviderRef = authProvider;

    final tempId = _ensureOptimisticMessage(
      authProvider: authProvider,
      conversationId: conversationId,
      content: content,
      type: type,
      existingTempId: existingTempId,
      callbackData: callbackData,
      metadata: metadata,
      forceE2eeEncrypt: forceE2eeEncrypt,
    );

    try {
      final Map<String, dynamic> bodyPayload = {
        "content": content,
        "messageType": type.name,
        "isEncrypted": false,
        if (callbackData != null && callbackData.isNotEmpty)
          "callbackData": callbackData,
        if (metadata != null && metadata.toJson().isNotEmpty)
          "metadata": metadata.toJson(),
      };

      final needsE2ee =
          (type == MessageType.TEXT && callbackData == null) ||
          forceE2eeEncrypt;
      EncryptedMessagePayload? encryptedPayload;
      if (needsE2ee) {
        final conv = await _resolveConversationForSend(
          authProvider,
          conversationId,
        );
        final hasBotMember = conv != null && conv.members.any((m) => m.isBot);
        if (!hasBotMember) {
          if (_e2eeKeyStorageError) {
            _errorMessage =
                'Encrypted key storage unavailable. Tap Retry to unlock keys.';
            _markOptimisticFailed(tempId, _errorMessage!);
            return false;
          }
          if (conv == null) {
            _errorMessage = 'Encryption failed - message not sent';
            _markOptimisticFailed(tempId, _errorMessage!);
            return false;
          }
          try {
            encryptedPayload = await E2eeService.instance
                .encryptMessageForConversation(
                  authProvider,
                  conversation: conv,
                  plaintext: content,
                );
          } on E2eeKeyStorageException catch (e) {
            _setE2eeKeyStorageError(e);
            _markOptimisticFailed(tempId, _errorMessage!);
            return false;
          }
          if (encryptedPayload == null) {
            _errorMessage = 'Encryption failed - message not sent';
            _markOptimisticFailed(tempId, _errorMessage!);
            return false;
          }
          if (encryptedPayload.content.length > 65536) {
            _errorMessage =
                "Encrypted message payload exceeds maximum 65,536 characters.";
            _markOptimisticFailed(tempId, _errorMessage!);
            return false;
          }
          bodyPayload["content"] = encryptedPayload.content;
          bodyPayload["isEncrypted"] = true;
          bodyPayload["encryptionAlgorithm"] =
              encryptedPayload.encryptionAlgorithm;
          bodyPayload["senderKeyVersion"] = encryptedPayload.senderKeyVersion;
          bodyPayload["encryptionIv"] = encryptedPayload.encryptionIv;
          _pendingPayloads[tempId]?.decryptedContentOverride = content;
        }
      }

      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/$conversationId/messages'),
              headers: _headers(token),
              body: json.encode(bodyPayload),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 201 || response.statusCode == 200) {
        var newMessage = MessageResponse.fromJson(json.decode(response.body));
        if (newMessage.isEncrypted && encryptedPayload != null) {
          E2eeService.instance.rememberPlaintext(
            authProvider.currentUserId?.trim() ?? '',
            newMessage,
            content,
          );
          newMessage = newMessage.copyWith(decryptedContent: content);
        }
        _pendingPayloads.remove(tempId);

        if (_activeConversationId == conversationId) {
          final existingServerIdx =
              _currentMessages.indexWhere((m) => m.id == newMessage.id);
          final tempIdx = _currentMessages.indexWhere((m) => m.id == tempId);
          final stableClientKey = existingServerIdx != -1
              ? (_currentMessages[existingServerIdx].clientKey ?? tempId)
              : tempId;
          newMessage = newMessage.copyWith(clientKey: stableClientKey);

          if (existingServerIdx != -1) {
            _currentMessages[existingServerIdx] = newMessage;
            if (tempIdx != -1 && tempIdx != existingServerIdx) {
              _currentMessages.removeAt(tempIdx);
            }
          } else if (tempIdx != -1) {
            _currentMessages[tempIdx] = newMessage;
          } else {
            _currentMessages.insert(0, newMessage);
          }
        }
        final idx = _conversations.indexWhere((c) => c.id == conversationId);
        if (idx != -1) {
          final targetChat = _conversations.removeAt(idx);
          final updatedChat = ConversationResponse(
            id: targetChat.id,
            type: targetChat.type,
            name: targetChat.name,
            description: targetChat.description,
            createdAt: targetChat.createdAt,
            lastMessageAt: newMessage.createdAt ?? DateTime.now(),
            members: targetChat.members,
            lastMessage: newMessage,
            status: targetChat.status,
            requesterId: targetChat.requesterId,
            backgroundTemplate: targetChat.backgroundTemplate,
          );
          _conversations.insert(0, updatedChat);
        } else {
          fetchConversations(authProvider);
        }
        // Persist the new state to the local cache right away.
        _scheduleConversationCacheSave(authProvider);
        if (_activeConversationId == conversationId) {
          _scheduleMessageCacheSave(authProvider, conversationId);
        }
        notifyListeners();
        return true;
      } else {
        _errorMessage =
            _parseE2eeRequiredReason(response) ??
            "Message not sent (${response.statusCode})";
      }
    } on TimeoutException {
      _errorMessage = "Message not sent: connection timed out.";
    } catch (e) {
      debugPrint("Failed to send message: $e");
      _errorMessage = "Message not sent. Check your connection.";
    }
    _markOptimisticFailed(tempId, _errorMessage ?? 'Message not sent');
    return false;
  }

  /// "Compress-then-Encrypt" E2EE sender flow for images & videos (mobile/desktop):
  /// 1) Compress & strip EXIF/GPS metadata
  /// 2) Stream-encrypt chunks with fresh 256-bit AES-GCM key + 12-byte IV
  /// 3) Compute single-pass SHA-256 checksum over encrypted blob
  /// 4) Upload opaque `.bin` blob via resumable chunks
  /// 5) Pre-cache sender copy & send descriptor inside E2EE message envelope.
  Future<bool> uploadAndSendEncryptedMedia(
    AuthProvider authProvider,
    String conversationId,
    File file, {
    required MessageType mediaType,
    Function(double progress)? onProgress,
    String? existingTempId,
  }) async {
    _errorMessage = null;
    final fileName = file.path.split(RegExp(r'[/\\]')).last;
    final tempId = _ensureOptimisticMessage(
      authProvider: authProvider,
      conversationId: conversationId,
      content: fileName,
      type: mediaType,
      existingTempId: existingTempId,
      file: file,
      overrideType: mediaType,
    );

    final conv = await _resolveConversationForSend(
      authProvider,
      conversationId,
    );
    final hasBotMember = conv != null && conv.members.any((m) => m.isBot);
    if (hasBotMember) {
      if (mediaType == MessageType.IMAGE) {
        final compressed =
            await MediaCompressionService.instance.compressAndStripImageFile(file);
        try {
          final bytes = await (compressed.file ?? file).readAsBytes();
          return await uploadAndSendMessage(
            authProvider,
            conversationId,
            bytes,
            fileName,
            overrideType: mediaType,
            existingTempId: tempId,
          );
        } finally {
          await compressed.disposeTemp();
        }
      }
      return await uploadResumableMedia(
        authProvider,
        conversationId,
        file,
        overrideType: mediaType,
        onProgress: onProgress,
        existingTempId: tempId,
      );
    }

    if (_e2eeKeyStorageError) {
      _errorMessage =
          'Encrypted key storage unavailable. Tap Retry to unlock keys.';
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    }

    if (conv == null) {
      _errorMessage = 'Encryption failed - message not sent';
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    }

    final token = authProvider.accessToken;
    if (token == null || token.isEmpty) {
      _errorMessage = "Not authenticated.";
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    }

    CompressedMediaFile? compressed;
    EncryptedBlobResult? encryptedBlob;
    try {
      compressed = mediaType == MessageType.IMAGE
          ? await MediaCompressionService.instance.compressAndStripImageFile(file)
          : await MediaCompressionService.instance.compressAndStripVideoFile(file);

      final plainFile = compressed.file ?? file;
      encryptedBlob = await EncryptedMediaService.instance.encryptFileToTempBlob(
        plainFile,
        mimeType: compressed.mimeType,
      );

      final opaqueName = 'enc_${const Uuid().v4()}.bin';
      final encFile = encryptedBlob.encryptedFile!;
      String? remoteUrl = await ResumableUploadManager().uploadFile(
        file: encFile,
        conversationId: conversationId,
        messageType: mediaType,
        accessToken: token,
        overrideFileName: opaqueName,
        customMimeType: 'application/octet-stream',
        precomputedSha256: encryptedBlob.sha256Checksum,
        isEncrypted: true,
        onRefreshToken: () async {
          final ok = await authProvider.refreshAccessToken();
          return ok ? authProvider.accessToken : null;
        },
        onProgress: onProgress,
      );

      // Fallback to multipart endpoint if chunked upload endpoint is unavailable
      // for small blobs.
      if (remoteUrl == null && encryptedBlob.encryptedSize <= 10 * 1024 * 1024) {
        final encBytes = await encFile.readAsBytes();
        final data = await _uploadFileRaw(
          authProvider,
          encBytes,
          opaqueName,
          isEncrypted: true,
          sha256Checksum: encryptedBlob.sha256Checksum,
          conversationId: conversationId,
        );
        remoteUrl = (data?['fileUrl'] ?? data?['url'])?.toString().trim();
      }

      if (remoteUrl == null || remoteUrl.isEmpty) {
        _errorMessage = "Encrypted media upload failed. Tap to retry.";
        _markOptimisticFailed(tempId, _errorMessage!);
        return false;
      }

      final descriptor = encryptedBlob.buildDescriptor(remoteUrl);
      final mediaObjectId = ResumableUploadManager.extractMediaObjectId(
        remoteUrl,
      );
      final myUserId = authProvider.currentUserId?.trim() ?? '';
      await EncryptedMediaService.instance.precacheSenderPlainFile(
        userId: myUserId,
        compressedPlainFile: plainFile,
        descriptor: descriptor,
      );

      return await sendMessage(
        authProvider,
        conversationId,
        descriptor.toJsonString(),
        type: mediaType,
        existingTempId: tempId,
        metadata: mediaObjectId != null
            ? MessageMetadata(mediaObjectId: mediaObjectId)
            : null,
        forceE2eeEncrypt: true,
      );
    } catch (e) {
      debugPrint('[E2EE Media] Sender pipeline error: $e');
      _errorMessage = "Encrypted media upload failed. Tap to retry.";
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    } finally {
      await encryptedBlob?.disposeTempEncryptedFile();
      await compressed?.disposeTemp();
    }
  }

  /// "Compress-then-Encrypt" E2EE sender flow for Flutter Web / byte uploads.
  Future<bool> uploadAndSendEncryptedMediaBytes(
    AuthProvider authProvider,
    String conversationId,
    Uint8List bytes,
    String fileName, {
    required MessageType mediaType,
    String? existingTempId,
  }) async {
    _errorMessage = null;
    final tempId = _ensureOptimisticMessage(
      authProvider: authProvider,
      conversationId: conversationId,
      content: fileName,
      type: mediaType,
      existingTempId: existingTempId,
      bytes: bytes,
      fileName: fileName,
      overrideType: mediaType,
    );

    final conv = await _resolveConversationForSend(
      authProvider,
      conversationId,
    );
    final hasBotMember = conv != null && conv.members.any((m) => m.isBot);
    if (hasBotMember) {
      return await uploadAndSendMessage(
        authProvider,
        conversationId,
        bytes,
        fileName,
        overrideType: mediaType,
        existingTempId: tempId,
      );
    }

    if (_e2eeKeyStorageError) {
      _errorMessage =
          'Encrypted key storage unavailable. Tap Retry to unlock keys.';
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    }

    if (conv == null) {
      _errorMessage = 'Encryption failed - message not sent';
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    }

    try {
      Uint8List plainBytes = bytes;
      String mimeType = mediaType == MessageType.VIDEO ? 'video/mp4' : 'image/jpeg';
      if (mediaType == MessageType.IMAGE) {
        final cmp = await MediaCompressionService.instance
            .compressAndStripImageBytes(bytes, fileName: fileName);
        if (cmp.bytes != null && cmp.bytes!.isNotEmpty) {
          plainBytes = cmp.bytes!;
        }
        mimeType = cmp.mimeType;
      }

      final encryptedBlob = await EncryptedMediaService.instance
          .encryptBytesChunked(plainBytes, mimeType: mimeType);

      final opaqueName = 'enc_${const Uuid().v4()}.bin';
      final encBytes = encryptedBlob.encryptedBytes!;
      String? remoteUrl;
      final token = authProvider.accessToken;
      if (token != null &&
          token.isNotEmpty &&
          encBytes.length > ResumableUploadManager.chunkSize) {
        remoteUrl = await ResumableUploadManager().uploadBytes(
          bytes: encBytes,
          conversationId: conversationId,
          messageType: mediaType,
          accessToken: token,
          displayLabel: opaqueName,
          customMimeType: 'application/octet-stream',
          precomputedSha256: encryptedBlob.sha256Checksum,
          isEncrypted: true,
          onRefreshToken: () async {
            final ok = await authProvider.refreshAccessToken();
            return ok ? authProvider.accessToken : null;
          },
        );
      }

      if (remoteUrl == null || remoteUrl.isEmpty) {
        final data = await _uploadFileRaw(
          authProvider,
          encBytes,
          opaqueName,
          isEncrypted: true,
          sha256Checksum: encryptedBlob.sha256Checksum,
          conversationId: conversationId,
        );
        remoteUrl = (data?['fileUrl'] ?? data?['url'])?.toString().trim();
      }
      if (remoteUrl == null || remoteUrl.isEmpty) {
        _errorMessage = "Encrypted media upload failed. Tap to retry.";
        _markOptimisticFailed(tempId, _errorMessage!);
        return false;
      }

      final descriptor = encryptedBlob.buildDescriptor(remoteUrl);
      final mediaObjectId = ResumableUploadManager.extractMediaObjectId(
        remoteUrl,
      );
      EncryptedMediaService.instance.precacheSenderWebBytes(
        userId: authProvider.currentUserId?.trim() ?? '',
        plainBytes: plainBytes,
        descriptor: descriptor,
      );

      return await sendMessage(
        authProvider,
        conversationId,
        descriptor.toJsonString(),
        type: mediaType,
        existingTempId: tempId,
        metadata: mediaObjectId != null
            ? MessageMetadata(mediaObjectId: mediaObjectId)
            : null,
        forceE2eeEncrypt: true,
      );
    } catch (e) {
      debugPrint('[E2EE Media Web] Sender pipeline error: $e');
      _errorMessage = "Encrypted media upload failed. Tap to retry.";
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    }
  }

  /// Resumable chunked upload with low memory usage and automatic resume.
  Future<bool> uploadResumableMedia(
    AuthProvider authProvider,
    String conversationId,
    File file, {
    MessageType? overrideType,
    Function(double progress)? onProgress,
    String? existingTempId,
  }) async {
    _errorMessage = null;
    final mediaType = overrideType ?? MessageType.FILE;
    final fileName = file.path.split(RegExp(r'[/\\]')).last;
    final tempId = _ensureOptimisticMessage(
      authProvider: authProvider,
      conversationId: conversationId,
      content: fileName,
      type: mediaType,
      existingTempId: existingTempId,
      file: file,
      overrideType: overrideType,
    );

    final token = authProvider.accessToken;
    if (token == null) {
      _errorMessage = "Not authenticated.";
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    }

    final url = await ResumableUploadManager().uploadFile(
      file: file,
      conversationId: conversationId,
      messageType: mediaType,
      accessToken: token,
      onRefreshToken: () async {
        final ok = await authProvider.refreshAccessToken();
        return ok ? authProvider.accessToken : null;
      },
      onProgress: onProgress,
    );

    if (url != null) {
      final mediaObjectId = ResumableUploadManager.extractMediaObjectId(url);
      return await sendMessage(
        authProvider,
        conversationId,
        url,
        type: mediaType,
        existingTempId: tempId,
        metadata: mediaObjectId != null
            ? MessageMetadata(mediaObjectId: mediaObjectId)
            : null,
      );
    } else {
      _errorMessage =
          "Upload failed or interrupted. Tap to retry.";
      _markOptimisticFailed(tempId, _errorMessage!);
      return false;
    }
  }

  Future<Map<String, dynamic>?> _uploadFileRaw(
    AuthProvider authProvider,
    List<int> bytes,
    String fileName, {
    bool isEncrypted = false,
    String? sha256Checksum,
    String? conversationId,
  }) async {
    try {
      final uri = Uri.parse('$REST_URL/api/files/upload');
      final response = await authProvider
          .authorizedRequest((token) async {
            final request = http.MultipartRequest('POST', uri);
            request.headers['Authorization'] = 'Bearer $token';
            if (isEncrypted) {
              request.fields['isEncrypted'] = 'true';
            }
            if (sha256Checksum != null && sha256Checksum.isNotEmpty) {
              request.fields['fileHash'] = sha256Checksum.toLowerCase();
            }
            if (conversationId != null && conversationId.isNotEmpty) {
              request.fields['conversationId'] = conversationId;
            }
            request.files.add(
              http.MultipartFile.fromBytes(
                'file',
                bytes,
                filename: fileName,
                contentType: isEncrypted
                    ? MediaType('application', 'octet-stream')
                    : null,
              ),
            );
            final streamedResponse = await request.send();
            return await http.Response.fromStream(streamedResponse);
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      } else {
        _errorMessage = "Failed to upload file (${response.statusCode})";
      }
    } catch (e) {
      debugPrint('Error uploading file: $e');
      _errorMessage = "Error uploading file. Check connection.";
    }
    return null;
  }

  Future<String?> uploadBackgroundImage(
    AuthProvider authProvider,
    List<int> bytes,
    String fileName,
  ) async {
    _errorMessage = null;
    final data = await _uploadFileRaw(authProvider, bytes, fileName);
    if (data == null) {
      notifyListeners();
      return null;
    }
    final url = (data['url'] ?? data['fileUrl'])?.toString().trim();
    if (url == null || url.isEmpty) return null;
    return url;
  }

  Future<bool> uploadAndSendMessage(
    AuthProvider authProvider,
    String conversationId,
    List<int> bytes,
    String fileName, {
    MessageType? overrideType,
    String? existingTempId,
  }) async {
    _errorMessage = null;
    final optimisticType = overrideType ?? MessageType.FILE;
    final tempId = _ensureOptimisticMessage(
      authProvider: authProvider,
      conversationId: conversationId,
      content: fileName,
      type: optimisticType,
      existingTempId: existingTempId,
      bytes: bytes,
      fileName: fileName,
      overrideType: overrideType,
    );

    final data = await _uploadFileRaw(
      authProvider,
      bytes,
      fileName,
      conversationId: conversationId,
    );
    if (data != null) {
      final String fileUrl = (data['url'] ?? data['fileUrl'])?.toString() ?? '';

      MessageType msgType = overrideType ?? MessageType.FILE;
      if (overrideType == null && data['messageType'] != null) {
        final typeStr = data['messageType'].toString().toUpperCase();
        msgType = MessageType.values.firstWhere(
          (e) => e.name.toUpperCase() == typeStr,
          orElse: () => MessageType.FILE,
        );
      }

      final mediaObjectId = ResumableUploadManager.extractMediaObjectId(fileUrl);
      return await sendMessage(
        authProvider,
        conversationId,
        fileUrl,
        type: msgType,
        existingTempId: tempId,
        metadata: mediaObjectId != null
            ? MessageMetadata(mediaObjectId: mediaObjectId)
            : null,
      );
    }
    _markOptimisticFailed(tempId, _errorMessage ?? 'Failed to upload file.');
    return false;
  }

  // ---------------------------------------------------------------------------
  // 5. Create or get private conversation
  // ---------------------------------------------------------------------------

  Future<ConversationResponse?> createPrivateConversation(
    AuthProvider authProvider,
    String recipientId,
  ) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await authProvider
            .authorizedRequest((token) async {
              return await http.post(
                Uri.parse('$baseUrl/private'),
                headers: _headers(token),
                body: jsonEncode({'recipientId': recipientId}),
              );
            })
            .timeout(_timeout);

        if (response.statusCode == 200 || response.statusCode == 201) {
          final conversation = ConversationResponse.fromJson(
            jsonDecode(response.body) as Map<String, dynamic>,
          );
          _upsertConversationAtTop(conversation);
          _scheduleConversationCacheSave(authProvider);
          notifyListeners();
          return conversation;
        }
        if (response.statusCode == 409 && attempt == 0) continue;

        debugPrint(
          'Failed to create private conversation: ${response.statusCode}\n${response.body}',
        );
        return null;
      } catch (e) {
        debugPrint('Error creating private conversation: $e');
        return null;
      }
    }
    return null;
  }

  void _upsertConversationAtTop(ConversationResponse conversation) {
    _conversations.removeWhere((c) => c.id == conversation.id);
    _conversations.insert(0, conversation);
  }

  Future<ConversationResponse?> createGroupConversation(
    AuthProvider authProvider, {
    required String name,
    String? description,
    required List<String> memberIds,
  }) async {
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/group'),
              headers: _headers(token),
              body: jsonEncode({
                'name': name,
                if (description != null && description.isNotEmpty)
                  'description': description,
                'memberIds': memberIds,
              }),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final conversation = ConversationResponse.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
        _upsertConversationAtTop(conversation);
        _scheduleConversationCacheSave(authProvider);
        notifyListeners();
        return conversation;
      }
      debugPrint(
        'Failed to create group conversation: ${response.statusCode}\n${response.body}',
      );
      return null;
    } catch (e) {
      debugPrint('Error creating group conversation: $e');
      return null;
    }
  }

  void _updateConversationMembersLocally(
    String conversationId,
    List<ConversationMemberResponse> members,
  ) {
    final idx = _conversations.indexWhere((c) => c.id == conversationId);
    if (idx == -1) return;
    _conversations[idx] = _conversations[idx].copyWith(members: members);
    notifyListeners();
  }

  bool _applyMembersResponse(String conversationId, String responseBody) {
    if (responseBody.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(responseBody);
      List<dynamic>? rawList;
      if (decoded is List) {
        rawList = decoded;
      } else if (decoded is Map<String, dynamic>) {
        if (decoded['members'] is List) {
          rawList = decoded['members'] as List<dynamic>;
        } else if (decoded['data'] is List) {
          rawList = decoded['data'] as List<dynamic>;
        }
      }
      if (rawList != null) {
        final members = rawList
            .whereType<Map>()
            .map(
              (m) => ConversationMemberResponse.fromJson(
                Map<String, dynamic>.from(m),
              ),
            )
            .toList();
        _updateConversationMembersLocally(conversationId, members);
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<List<ConversationMemberResponse>?> fetchConversationMembers(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse('$baseUrl/$conversationId/members'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200) {
        if (_applyMembersResponse(conversationId, response.body)) {
          final idx = _conversations.indexWhere((c) => c.id == conversationId);
          return idx != -1 ? _conversations[idx].members : null;
        }
      }
      return null;
    } catch (e) {
      debugPrint("Error fetching group members: $e");
      return null;
    }
  }

  Future<bool> addMembersToGroup(
    AuthProvider authProvider,
    String conversationId,
    List<String> newMemberIds, {
    String? role,
    MemberPermissions? permissions,
  }) async {
    try {
      final Map<String, dynamic> payload = {'userIds': newMemberIds};
      if (role != null && role.isNotEmpty) {
        payload['role'] = role;
      }
      if (permissions != null) {
        payload['permissions'] = permissions.toJson();
      }

      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/$conversationId/members'),
              headers: _headers(token),
              body: jsonEncode(payload),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        if (!_applyMembersResponse(conversationId, response.body)) {
          final fetched = await fetchConversationMembers(
            authProvider,
            conversationId,
          );
          if (fetched == null) {
            await fetchConversations(authProvider);
          }
        }
        return true;
      }
      return false;
    } catch (e) {
      debugPrint("Error adding group members: $e");
      return false;
    }
  }

  Future<bool> removeGroupMember(
    AuthProvider authProvider,
    String conversationId,
    String memberUserId,
  ) async {
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.delete(
              Uri.parse('$baseUrl/$conversationId/members/$memberUserId'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 204) {
        final idx = _conversations.indexWhere((c) => c.id == conversationId);
        if (idx != -1) {
          final updatedMembers = _conversations[idx].members
              .where((m) => m.userId != memberUserId)
              .toList();
          _conversations[idx] = _conversations[idx].copyWith(
            members: updatedMembers,
          );
          notifyListeners();
        }
        return true;
      }
      return false;
    } catch (e) {
      debugPrint("Error removing group member: $e");
      return false;
    }
  }

  Future<bool> updateMemberPermissions(
    AuthProvider authProvider,
    String conversationId,
    String memberUserId, {
    String? role,
    Map<String, dynamic>? permissions,
  }) async {
    try {
      final Map<String, dynamic> payload = {};
      if (role != null && role.isNotEmpty) {
        payload['role'] = role;
      }
      if (permissions != null) {
        payload.addAll(permissions);
      }

      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.patch(
              Uri.parse(
                '$baseUrl/$conversationId/members/$memberUserId/permissions',
              ),
              headers: _headers(token),
              body: jsonEncode(payload),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 204) {
        bool updatedFromBody = false;
        if (response.body.trim().isNotEmpty) {
          try {
            final decoded = jsonDecode(response.body);
            if (decoded is Map<String, dynamic> &&
                decoded.containsKey('userId')) {
              final updatedMember = ConversationMemberResponse.fromJson(
                decoded,
              );
              final idx = _conversations.indexWhere(
                (c) => c.id == conversationId,
              );
              if (idx != -1) {
                final members = _conversations[idx].members
                    .map((m) => m.userId == memberUserId ? updatedMember : m)
                    .toList();
                _conversations[idx] = _conversations[idx].copyWith(
                  members: members,
                );
                notifyListeners();
                updatedFromBody = true;
              }
            }
          } catch (_) {}
        }

        if (!updatedFromBody) {
          final idx = _conversations.indexWhere((c) => c.id == conversationId);
          if (idx != -1) {
            final members = _conversations[idx].members.map((m) {
              if (m.userId != memberUserId) return m;
              return m.copyWith(
                role: role ?? m.role,
                permissions: permissions != null
                    ? m.permissions.copyWith(
                        canSendMessages:
                            permissions['canSendMessages'] as bool?,
                        canSendMedia: permissions['canSendMedia'] as bool?,
                        canAddMembers: permissions['canAddMembers'] as bool?,
                        canRemoveMembers:
                            permissions['canRemoveMembers'] as bool?,
                        canEditGroupInfo:
                            permissions['canEditGroupInfo'] as bool?,
                        canStartCalls: permissions['canStartCalls'] as bool?,
                      )
                    : null,
              );
            }).toList();
            _conversations[idx] = _conversations[idx].copyWith(
              members: members,
            );
            notifyListeners();
          }
        }
        return true;
      }
      return false;
    } catch (e) {
      debugPrint("Error updating member permissions: $e");
      return false;
    }
  }

  Future<bool> updateBackgroundTemplate(
    AuthProvider authProvider,
    String conversationId,
    String? backgroundTemplate,
  ) async {
    final normalized =
        (backgroundTemplate == null || backgroundTemplate.trim().isEmpty)
        ? null
        : backgroundTemplate.trim();
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.patch(
              Uri.parse('$baseUrl/$conversationId/background'),
              headers: _headers(token),
              body: jsonEncode({'backgroundTemplate': normalized}),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 204) {
        final idx = _conversations.indexWhere((c) => c.id == conversationId);
        if (idx != -1) {
          _conversations[idx] = _conversations[idx].copyWith(
            backgroundTemplate: normalized,
            clearBackgroundTemplate: normalized == null,
          );
          notifyListeners();
        }
        return true;
      }
      return false;
    } catch (e) {
      debugPrint("Error updating background template: $e");
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 5b. Live Location Sharing
  // ---------------------------------------------------------------------------

  final Map<String, Map<String, LiveLocationSessionData>>
  _liveLocationsByConversation = {};

  List<LiveLocationSessionData> activeLiveLocationsFor(String conversationId) {
    final map = _liveLocationsByConversation[conversationId];
    if (map == null || map.isEmpty) return const [];
    final active = map.values.where((s) => s.isActive).toList()
      ..sort(
        (a, b) => (b.startedAt ?? DateTime(0)).compareTo(
          a.startedAt ?? DateTime(0),
        ),
      );
    return active;
  }

  LiveLocationSessionData? liveLocationBySession(
    String conversationId,
    String sessionId,
  ) {
    return _liveLocationsByConversation[conversationId]?[sessionId];
  }

  void _upsertLiveLocationSession(LiveLocationSessionData session) {
    if (session.conversationId.isEmpty || session.sessionId.isEmpty) return;
    final bySession = _liveLocationsByConversation.putIfAbsent(
      session.conversationId,
      () => {},
    );
    if (session.status == 'ACTIVE') {
      // Backend closes any prior ACTIVE session by the same user in this chat.
      bySession.updateAll((key, existing) {
        if (existing.userId == session.userId &&
            existing.sessionId != session.sessionId &&
            existing.status == 'ACTIVE') {
          return existing.copyWith(status: 'ENDED');
        }
        return existing;
      });
    }
    bySession[session.sessionId] = session;
  }

  void _handleLiveLocationEvent(Map<String, dynamic> raw) {
    try {
      final event = LiveLocationSessionData.fromJson(raw);
      if (event.conversationId.isEmpty || event.sessionId.isEmpty) return;

      _upsertLiveLocationSession(event);

      if (event.eventType == 'LIVE_LOCATION_ENDED' ||
          event.eventType == 'LIVE_LOCATION_EXPIRED' ||
          event.status != 'ACTIVE') {
        if (LiveLocationBackgroundService.activeSessionId == event.sessionId) {
          unawaited(LiveLocationBackgroundService.stop());
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Error handling live location event: $e');
    }
  }

  Future<void> fetchActiveLiveLocations(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse('$baseUrl/$conversationId/live-locations'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is List) {
          final Map<String, LiveLocationSessionData> next = {};
          for (final item in decoded.whereType<Map>()) {
            final session = LiveLocationSessionData.fromJson(
              Map<String, dynamic>.from(item),
            );
            if (session.sessionId.isNotEmpty) {
              next[session.sessionId] = session;
            }
          }
          _liveLocationsByConversation[conversationId] = next;
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('Error fetching active live locations: $e');
    }
  }

  Future<LiveLocationSessionData?> startLiveLocation(
    AuthProvider authProvider,
    String conversationId, {
    required double latitude,
    required double longitude,
    required int durationSeconds,
    String? label,
    double? heading,
    double? speed,
    String chatTitle = 'Chat',
  }) async {
    try {
      final body = <String, dynamic>{
        'latitude': latitude,
        'longitude': longitude,
        'durationSeconds': durationSeconds,
        if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
        if (heading != null) 'heading': heading,
        if (speed != null) 'speed': speed,
      };

      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/$conversationId/live-locations'),
              headers: _headers(token),
              body: jsonEncode(body),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final session = LiveLocationSessionData.fromJson(decoded);
        _upsertLiveLocationSession(session);
        _stompService.subscribeToLiveLocation(
          conversationId,
          _handleLiveLocationEvent,
        );

        final token = authProvider.accessToken ?? '';
        final expiresAt =
            session.expiresAt ??
            DateTime.now().add(Duration(seconds: durationSeconds));

        if (token.isNotEmpty && session.sessionId.isNotEmpty) {
          await LiveLocationBackgroundService.start(
            accessToken: token,
            conversationId: conversationId,
            sessionId: session.sessionId,
            expiresAt: expiresAt,
            chatTitle: chatTitle,
            onFallbackPosition: (pos) {
              if (_stompService.isConnected) {
                _stompService.sendLiveLocationUpdate(
                  conversationId,
                  sessionId: session.sessionId,
                  latitude: pos.latitude,
                  longitude: pos.longitude,
                  heading: pos.heading >= 0 ? pos.heading : null,
                  speed: pos.speed >= 0 ? pos.speed : null,
                );
              } else {
                unawaited(
                  updateLiveLocationRest(
                    authProvider,
                    conversationId,
                    session.sessionId,
                    latitude: pos.latitude,
                    longitude: pos.longitude,
                    heading: pos.heading >= 0 ? pos.heading : null,
                    speed: pos.speed >= 0 ? pos.speed : null,
                  ),
                );
              }
            },
            onExpired: () {
              final cur = liveLocationBySession(
                conversationId,
                session.sessionId,
              );
              if (cur != null) {
                _upsertLiveLocationSession(cur.copyWith(status: 'EXPIRED'));
                notifyListeners();
              }
            },
          );
        }

        notifyListeners();
        return session;
      }
      return null;
    } catch (e) {
      debugPrint('Error starting live location: $e');
      return null;
    }
  }

  Future<bool> updateLiveLocationRest(
    AuthProvider authProvider,
    String conversationId,
    String sessionId, {
    required double latitude,
    required double longitude,
    double? heading,
    double? speed,
    String? label,
  }) async {
    try {
      final body = <String, dynamic>{
        'latitude': latitude,
        'longitude': longitude,
        if (heading != null) 'heading': heading,
        if (speed != null) 'speed': speed,
        if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
      };
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.patch(
              Uri.parse(
                '$baseUrl/$conversationId/live-locations/$sessionId',
              ),
              headers: _headers(token),
              body: jsonEncode(body),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        _upsertLiveLocationSession(LiveLocationSessionData.fromJson(decoded));
        notifyListeners();
        return true;
      }
      if (response.statusCode == 409 || response.statusCode == 410) {
        await LiveLocationBackgroundService.stop();
      }
      return false;
    } catch (e) {
      debugPrint('Error updating live location: $e');
      return false;
    }
  }

  Future<bool> stopLiveLocation(
    AuthProvider authProvider,
    String conversationId,
    String sessionId,
  ) async {
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse(
                '$baseUrl/$conversationId/live-locations/$sessionId/stop',
              ),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 ||
          response.statusCode == 204 ||
          response.statusCode == 404 ||
          response.statusCode == 410) {
        if (LiveLocationBackgroundService.activeSessionId == sessionId) {
          await LiveLocationBackgroundService.stop();
        }
        final existing = liveLocationBySession(conversationId, sessionId);
        if (existing != null) {
          _upsertLiveLocationSession(
            existing.copyWith(status: 'ENDED', endedAt: DateTime.now()),
          );
        }
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error stopping live location: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 6. Mark as read & Edit & Delete
  // ---------------------------------------------------------------------------

  Future<void> markConversationRead(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    if (_activeConversationId != conversationId) return;
    final myId = authProvider.currentUserId?.trim() ?? '';
    if (myId.isEmpty) return;

    final hasUnreadIncoming =
        _currentMessages.any((m) => m.senderId != myId && !m.isRead);
    final chatIdx = _conversations.indexWhere((c) => c.id == conversationId);
    final lastMsg = chatIdx != -1 ? _conversations[chatIdx].lastMessage : null;
    final hasUnreadLast =
        lastMsg != null && lastMsg.senderId != myId && !lastMsg.isRead;

    if (!hasUnreadIncoming && !hasUnreadLast) return;

    // Optimistically mark incoming messages as read locally so Chat List
    // immediately clears the unread indicator.
    bool changed = false;
    for (int i = 0; i < _currentMessages.length; i++) {
      final m = _currentMessages[i];
      if (m.senderId != myId && !m.isRead) {
        _currentMessages[i] = m.copyWith(isRead: true);
        changed = true;
      }
    }
    if (hasUnreadLast && chatIdx != -1) {
      _conversations[chatIdx] = _conversations[chatIdx].copyWith(
        lastMessage: lastMsg.copyWith(isRead: true),
      );
      changed = true;
    }
    if (changed) {
      _scheduleConversationCacheSave(authProvider);
      _scheduleMessageCacheSave(authProvider, conversationId);
      notifyListeners();
    }

    final okAll = await markAllMessagesAsRead(authProvider, conversationId);
    if (!okAll) {
      await markAsRead(authProvider, conversationId);
    }
  }

  Future<bool> markAsRead(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    if (_activeConversationId != conversationId || _currentMessages.isEmpty) {
      return false;
    }

    final myId = authProvider.currentUserId?.trim() ?? '';
    final latestIncoming = _currentMessages
        .where((m) => myId.isEmpty || m.senderId != myId)
        .firstOrNull;
    final lastId = latestIncoming?.id ?? _currentMessages.first.id;
    if (lastId == _lastMarkedReadId) return true;
    _lastMarkedReadId = lastId;

    try {
      final res = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/$conversationId/messages/$lastId/read'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      _lastMarkedReadId = null;
      debugPrint("Failed to mark as read: $e");
      return false;
    }
  }

  Future<bool> editMessage(
    AuthProvider authProvider,
    String messageId,
    String newContent,
  ) async {
    _errorMessage = null;
    final index = _currentMessages.indexWhere((m) => m.id == messageId);
    MessageResponse? originalMessage;
    if (index != -1) {
      originalMessage = _currentMessages[index];
      // Optimistic update
      _currentMessages[index] = originalMessage.copyWith(
        content: originalMessage.isEncrypted
            ? originalMessage.content
            : newContent,
        decryptedContent: originalMessage.isEncrypted ? newContent : null,
        editedAt: DateTime.now().toUtc(),
      );
      notifyListeners();
    }

    bool failAndRollback(String errorMessage) {
      _errorMessage = errorMessage;
      if (originalMessage != null &&
          index != -1 &&
          index < _currentMessages.length &&
          _currentMessages[index].id == messageId) {
        _currentMessages[index] = originalMessage;
      }
      notifyListeners();
      return false;
    }

    try {
      final Map<String, dynamic> editBody = {'content': newContent};
      EncryptedMessagePayload? encryptedPayload;
      if (originalMessage != null && originalMessage.isEncrypted) {
        if (_e2eeKeyStorageError) {
          return failAndRollback(
            'Encrypted key storage unavailable. Tap Retry to unlock keys.',
          );
        }
        final conv = await _resolveConversationForSend(
          authProvider,
          originalMessage.conversationId,
        );
        if (conv == null) {
          return failAndRollback('Encryption failed - edited message not sent');
        }
        try {
          encryptedPayload = await E2eeService.instance
              .encryptMessageForConversation(
                authProvider,
                conversation: conv,
                plaintext: newContent,
              );
        } on E2eeKeyStorageException catch (e) {
          _setE2eeKeyStorageError(e);
          return failAndRollback(e.message);
        }
        if (encryptedPayload == null) {
          return failAndRollback('Encryption failed - edited message not sent');
        }
        if (encryptedPayload.content.length > 65536) {
          return failAndRollback(
            'Encrypted message payload exceeds maximum 65,536 characters.',
          );
        }
        editBody['content'] = encryptedPayload.content;
        editBody['isEncrypted'] = true;
        editBody['encryptionAlgorithm'] =
            encryptedPayload.encryptionAlgorithm;
        editBody['senderKeyVersion'] = encryptedPayload.senderKeyVersion;
        editBody['encryptionIv'] = encryptedPayload.encryptionIv;
      }

      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.put(
              Uri.parse('$baseUrl/messages/$messageId'),
              headers: _headers(token),
              body: jsonEncode(editBody),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200) {
        var updatedMessage = MessageResponse.fromJson(
          jsonDecode(response.body),
        );
        if (updatedMessage.isEncrypted && encryptedPayload != null) {
          E2eeService.instance.rememberPlaintext(
            authProvider.currentUserId?.trim() ?? '',
            updatedMessage,
            newContent,
          );
          updatedMessage = updatedMessage.copyWith(
            decryptedContent: newContent,
          );
        }
        final targetIndex = _currentMessages.indexWhere(
          (m) => m.id == messageId,
        );
        if (targetIndex != -1) {
          _currentMessages[targetIndex] = updatedMessage;
          final activeId = _activeConversationId;
          if (activeId != null) {
            _scheduleMessageCacheSave(authProvider, activeId);
          }
          notifyListeners();
        }
        return true;
      }
      return failAndRollback(
        _parseE2eeRequiredReason(response) ??
            'Message not edited (${response.statusCode})',
      );
    } catch (e) {
      debugPrint("Failed to edit message: $e");
      return failAndRollback('Message not edited. Check your connection.');
    }
  }

  Future<bool> deleteMessage(
    AuthProvider authProvider,
    String messageId,
  ) async {
    final index = _currentMessages.indexWhere((m) => m.id == messageId);
    MessageResponse? removedMessage;
    if (index != -1) {
      removedMessage = _currentMessages.removeAt(index);
      notifyListeners();
    }

    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.delete(
              Uri.parse('$baseUrl/messages/$messageId'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 204) {
        if (_activeConversationId != null) {
          _scheduleMessageCacheSave(authProvider, _activeConversationId!);
        }
        return true;
      }
      // Rollback if delete fails
      if (removedMessage != null) {
        _currentMessages.insert(
          index.clamp(0, _currentMessages.length),
          removedMessage,
        );
        notifyListeners();
      }
      return false;
    } catch (e) {
      debugPrint("Failed to delete message: $e");
      if (removedMessage != null) {
        _currentMessages.insert(
          index.clamp(0, _currentMessages.length),
          removedMessage,
        );
        notifyListeners();
      }
      return false;
    }
  }

  /// Rename / update conversation details (Title, Description).
  static const String _groupAvatarPrefPrefix = 'group_avatar_override_';
  final Map<String, String> _localGroupAvatarOverrides = {};
  bool _loadedLocalGroupAvatars = false;

  String get _scopedGroupAvatarPrefix {
    final uid = (_sessionUserId ??
            authProviderUserId ??
            _authProviderRef?.currentUserId ??
            '')
        .trim();
    return uid.isEmpty ? _groupAvatarPrefPrefix : '$_groupAvatarPrefPrefix${uid}_';
  }

  String? groupAvatarUrlFor(ConversationResponse? convo) {
    if (convo == null || convo.type != ConversationType.GROUP) return null;
    final fromModel = convo.avatarUrl?.trim();
    if (fromModel != null && fromModel.isNotEmpty) return fromModel;
    final override = _localGroupAvatarOverrides[convo.id]?.trim();
    if (override != null && override.isNotEmpty) return override;
    if (!_loadedLocalGroupAvatars) {
      unawaited(_ensureLocalGroupAvatarsLoaded());
    }
    return null;
  }

  Future<void> _ensureLocalGroupAvatarsLoaded() async {
    if (_loadedLocalGroupAvatars) return;
    final prefix = _scopedGroupAvatarPrefix;
    if (prefix == _groupAvatarPrefPrefix) return;
    _loadedLocalGroupAvatars = true;
    final epoch = _sessionEpoch;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (epoch != _sessionEpoch) return;
      bool changed = false;
      for (final key in prefs.getKeys()) {
        if (!key.startsWith(prefix)) continue;
        final cid = key.substring(prefix.length);
        final val = prefs.getString(key)?.trim();
        if (val != null && val.isNotEmpty) {
          _localGroupAvatarOverrides[cid] = val;
          changed = true;
        }
      }
      if (changed && epoch == _sessionEpoch) notifyListeners();
    } catch (_) {}
  }

  String _guessImageMime(String fileName, String? explicitMime) {
    if (explicitMime != null && explicitMime.isNotEmpty) return explicitMime;
    final ext = fileName.split('.').last.toLowerCase();
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      default:
        return 'image/jpeg';
    }
  }

  /// Uploads and updates a GROUP conversation's profile photo.
  /// Tries `POST /api/conversations/{id}/image` first, and falls back to
  /// `uploadBackgroundImage` + `PUT /api/conversations/{id}` so it works
  /// seamlessly even before a dedicated multipart endpoint is deployed.
  Future<bool> updateGroupAvatar(
    AuthProvider authProvider,
    String conversationId,
    XFile image,
  ) async {
    try {
      final bytes = await image.readAsBytes();
      final filename =
          image.name.isNotEmpty ? image.name : 'group_avatar.jpg';
      final mime = _guessImageMime(filename, image.mimeType);
      String? resolvedAvatarUrl;

      // 1. Try dedicated multipart endpoint: POST /api/conversations/{id}/image
      try {
        final token = authProvider.accessToken;
        if (token != null && token.isNotEmpty) {
          final req = http.MultipartRequest(
            'POST',
            Uri.parse('$baseUrl/$conversationId/image'),
          );
          req.headers['Authorization'] = 'Bearer $token';
          req.files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: filename,
              contentType: MediaType.parse(mime),
            ),
          );
          final streamed =
              await req.send().timeout(const Duration(seconds: 45));
          final res = await http.Response.fromStream(streamed)
              .timeout(const Duration(seconds: 45));
          if (res.statusCode == 200 || res.statusCode == 201) {
            final body = jsonDecode(res.body);
            if (body is Map<String, dynamic>) {
              resolvedAvatarUrl = (body['avatarUrl'] ??
                      body['profileImageUrl'] ??
                      body['groupImageUrl'] ??
                      body['imageUrl'] ??
                      body['url'])
                  ?.toString()
                  .trim();
            }
          }
        }
      } catch (e) {
        debugPrint('[GroupAvatar] Direct multipart endpoint fallback: $e');
      }

      // 2. Fallback: upload image via existing file upload endpoint and save via PUT
      if (resolvedAvatarUrl == null || resolvedAvatarUrl.isEmpty) {
        final uploaded =
            await uploadBackgroundImage(authProvider, bytes, filename);
        if (uploaded == null || uploaded.isEmpty) return false;
        resolvedAvatarUrl = uploaded;

        final existing =
            _conversations.where((c) => c.id == conversationId).firstOrNull;
        await updateConversation(
          authProvider,
          conversationId,
          name: existing?.name?.trim().isNotEmpty == true
              ? existing!.name!
              : 'Group',
          description: existing?.description,
          avatarUrl: resolvedAvatarUrl,
        );
      }

      _localGroupAvatarOverrides[conversationId] = resolvedAvatarUrl;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          '$_scopedGroupAvatarPrefix$conversationId',
          resolvedAvatarUrl,
        );
      } catch (_) {}

      final idx = _conversations.indexWhere((c) => c.id == conversationId);
      if (idx != -1) {
        _conversations[idx] =
            _conversations[idx].copyWith(avatarUrl: resolvedAvatarUrl);
        _scheduleConversationCacheSave(authProvider);
      }
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[GroupAvatar] Error updating group avatar: $e');
      return false;
    }
  }

  Future<bool> updateConversation(
    AuthProvider authProvider,
    String conversationId, {
    required String name,
    String? description,
    String? avatarUrl,
  }) async {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    ConversationResponse? originalChat;

    if (index != -1) {
      originalChat = _conversations[index];
      // Optimistic update
      _conversations[index] = originalChat.copyWith(
        name: name,
        description: description ?? originalChat.description,
        avatarUrl: avatarUrl ?? originalChat.avatarUrl,
      );
      notifyListeners();
    }

    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.put(
              Uri.parse('$baseUrl/$conversationId'),
              headers: _headers(token),
              body: jsonEncode({
                'name': name.trim(),
                if (description != null) 'description': description.trim(),
                if (avatarUrl != null && avatarUrl.trim().isNotEmpty) ...{
                  'avatarUrl': avatarUrl.trim(),
                  'profileImageUrl': avatarUrl.trim(),
                },
              }),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200) {
        var updated = ConversationResponse.fromJson(
          jsonDecode(response.body),
        );
        final fallbackAvatar =
            avatarUrl ?? originalChat?.avatarUrl ?? _localGroupAvatarOverrides[conversationId];
        if ((updated.avatarUrl == null || updated.avatarUrl!.isEmpty) &&
            fallbackAvatar != null &&
            fallbackAvatar.isNotEmpty) {
          updated = updated.copyWith(avatarUrl: fallbackAvatar);
        }
        final targetIndex = _conversations.indexWhere(
          (c) => c.id == conversationId,
        );
        if (targetIndex != -1) {
          _conversations[targetIndex] = updated;
        } else {
          _conversations.insert(0, updated);
        }
        _scheduleConversationCacheSave(authProvider);
        notifyListeners();
        return true;
      }

      // Rollback if server rejected
      if (originalChat != null &&
          index != -1 &&
          index < _conversations.length) {
        _conversations[index] = originalChat;
        notifyListeners();
      }
      return false;
    } catch (e) {
      debugPrint("Failed to update conversation: $e");
      if (originalChat != null &&
          index != -1 &&
          index < _conversations.length) {
        _conversations[index] = originalChat;
        notifyListeners();
      }
      return false;
    }
  }

  Future<bool> markAllMessagesAsRead(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    try {
      final res = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/$conversationId/read-all'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint("Failed to mark all as read: $e");
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 7. Realtime Handlers
  // ---------------------------------------------------------------------------

  void handleChatEvent(AuthProvider authProvider, ChatEvent event) {
    _authProviderRef = authProvider;
    final raw = event.message;
    final myId = authProvider.currentUserId?.trim() ?? '';
    final cachedPlain = raw.isEncrypted
        ? E2eeService.instance.getCachedPlaintext(myId, raw)
        : null;
    var m = cachedPlain != null
        ? raw.copyWith(decryptedContent: cachedPlain)
        : raw;

    if (_activeConversationId == m.conversationId) {
      final i = _currentMessages.indexWhere((x) => x.id == m.id);
      switch (event.type) {
        case ChatEventType.created:
          if (i == -1) {
            // If this is our own message echoing back via STOMP before the
            // HTTP POST finishes, merge cleanly into the optimistic placeholder
            // so we never show a duplicate or "🔒 Encrypted message" flash.
            int? localMatchIdx;
            if (myId.isNotEmpty && m.senderId == myId) {
              for (int idx = _currentMessages.length - 1; idx >= 0; idx--) {
                final candidate = _currentMessages[idx];
                if (candidate.isSending &&
                    candidate.conversationId == m.conversationId &&
                    candidate.type == m.type &&
                    _pendingPayloads.containsKey(candidate.id)) {
                  localMatchIdx = idx;
                  break;
                }
              }
            }
            if (localMatchIdx != null) {
              final localMsg = _currentMessages[localMatchIdx];
              final pending = _pendingPayloads[localMsg.id];
              if (pending != null &&
                  _isE2eeDecryptableType(pending.type) &&
                  m.isEncrypted &&
                  m.decryptedContent == null) {
                final plainForEcho =
                    pending.decryptedContentOverride ?? pending.content;
                E2eeService.instance.rememberPlaintext(myId, m, plainForEcho);
                m = m.copyWith(decryptedContent: plainForEcho);
              }
              m = m.copyWith(clientKey: localMsg.clientKey ?? localMsg.id);
              _currentMessages[localMatchIdx] = m;
            } else {
              _currentMessages.insert(0, m);
            }
          }
          break;
        case ChatEventType.edited:
        case ChatEventType.deleted:
          if (i != -1) {
            _currentMessages[i] = m.copyWith(
              clientKey: _currentMessages[i].clientKey,
            );
          }
          break;
      }
    }

    if (event.type == ChatEventType.created) {
      final idx = _conversations.indexWhere((c) => c.id == m.conversationId);
      if (idx != -1) {
        final targetChat = _conversations.removeAt(idx);
        final updatedChat = ConversationResponse(
          id: targetChat.id,
          type: targetChat.type,
          name: targetChat.name,
          description: targetChat.description,
          createdAt: targetChat.createdAt,
          lastMessageAt: m.createdAt ?? DateTime.now(),
          members: targetChat.members,
          lastMessage: m,
          status: targetChat.status,
          requesterId: targetChat.requesterId,
          backgroundTemplate: targetChat.backgroundTemplate,
        );
        _conversations.insert(0, updatedChat);
      } else {
        // Automatically fetch conversations if a message arrives for a chat not yet in list
        fetchConversations(authProvider);
      }
    }
    // Persist the real-time update to the local cache as well.
    _scheduleConversationCacheSave(authProvider);
    if (_activeConversationId == m.conversationId) {
      _scheduleMessageCacheSave(authProvider, m.conversationId);
    }

    notifyListeners();

    if (m.isEncrypted && m.decryptedContent == null) {
      unawaited(_decryptSingleMessageAndApply(authProvider, m));
    }
  }

  void Function(MessageResponse message)? onNewMessageNotification;
  final Set<String> _notifiedMessageIds = <String>{};

  /// Active group call sessions keyed by callSessionId.
  /// Updated in real-time from GROUP_CALL_STARTED / JOIN_CALL / LEAVE_CALL signals.
  final Map<String, ActiveGroupCallInfo> activeGroupCalls = {};

  /// Callback set by HomeScreen to show incoming call overlay.
  bool get activeCallOnAnotherDevice => _activeCallOnAnotherDevice;
  void Function(Map<String, dynamic> offer)? onIncomingCall;
  void Function(Map<String, dynamic> offer)? onCallWaiting;
  void Function(Map<String, dynamic> data)? onCallBusy;
  void Function()? onActiveCallOnAnotherDevice;
  void Function()? onCancelRinging;

  // ── Handle GROUP_CALL signals arriving via STOMP /user/queue/signal ─────────
  void handleGroupCallSignal(Map<String, dynamic> signal) {
    final type = signal['type']?.toString() ?? '';
    final sessionId = signal['callSessionId']?.toString().isNotEmpty == true
        ? signal['callSessionId'].toString()
        : signal['conversationId']?.toString() ?? '';
    final convId = signal['conversationId']?.toString() ?? '';
    final callerId =
        (signal['fromUserId'] ?? signal['callerUserId'])?.toString() ?? '';
    final rawParticipants = signal['activeParticipants'];
    final int participantCount;
    if (rawParticipants is List) {
      participantCount = rawParticipants.length;
    } else if (rawParticipants is Set) {
      participantCount = rawParticipants.length;
    } else {
      participantCount = 1;
    }
    final callEnded = signal['callEnded'] == true;
    final isVideo = signal['callType']?.toString().toUpperCase() == 'VIDEO' ||
        signal['isVideo'] == true;
    if (sessionId.isEmpty) return;

    if (type == 'GROUP_CALL_STARTED') {
      activeGroupCalls[sessionId] = ActiveGroupCallInfo(
        callSessionId: sessionId,
        conversationId: convId,
        callerUserId: callerId,
        participantCount: participantCount,
        isVideo: isVideo,
      );
      notifyListeners();
    } else if (type == 'CALL_ENDED' ||
        type == 'CALL-ENDED' ||
        type == 'CANCEL_RINGING' ||
        type == 'CALL_CANCEL' ||
        type == 'CALL_CANCELLED' ||
        type == 'END_CALL') {
      if (activeGroupCalls.remove(sessionId) != null) {
        notifyListeners();
      } else if (convId.isNotEmpty) {
        final keys = activeGroupCalls.entries
            .where((e) => e.value.conversationId == convId)
            .map((e) => e.key)
            .toList();
        if (keys.isNotEmpty) {
          for (final k in keys) {
            activeGroupCalls.remove(k);
          }
          notifyListeners();
        }
      }
      callSignaling.notifyCancelRinging(signal);
      if (!CallKitService.onCallDismissedStream.isClosed) {
        CallKitService.onCallDismissedStream.add(sessionId);
        if (convId.isNotEmpty && convId != sessionId) {
          CallKitService.onCallDismissedStream.add(convId);
        }
      }
      unawaited(CallRingtoneService.stop());
      unawaited(CallKitService.endAllCalls());
      markCallEnded();
    } else if (type == 'JOIN_CALL' || type == 'LEAVE_CALL') {
      if (callEnded) {
        activeGroupCalls.remove(sessionId);
      } else {
        final existing = activeGroupCalls[sessionId];
        if (existing != null) {
          activeGroupCalls[sessionId] = ActiveGroupCallInfo(
            callSessionId: sessionId,
            conversationId: existing.conversationId,
            callerUserId: existing.callerUserId,
            participantCount: participantCount,
            isVideo: isVideo || existing.isVideo,
          );
        } else if (type == 'JOIN_CALL' && convId.isNotEmpty) {
          activeGroupCalls[sessionId] = ActiveGroupCallInfo(
            callSessionId: sessionId,
            conversationId: convId,
            callerUserId: callerId,
            participantCount: participantCount,
            isVideo: isVideo,
          );
        }
      }
      notifyListeners();
    }
  }

  /// Clears all in-memory conversation and message state when the user logs out
  /// or switches accounts. The local disk cache is NOT cleared here —
  /// CacheService.clearUser handles that in AuthProvider.
  void resetForAccountSwitch({bool notify = true}) {
    _sessionEpoch++;
    _conversations = [];
    _pendingRequests = [];
    _currentMessages = [];
    _pendingPayloads.clear();
    _conversationPage = 0;
    _messagePage = 0;
    _hasMoreConversations = true;
    _hasMoreMessages = true;
    _isLoading = false;
    _isLoadingMoreConversations = false;
    _isFetchingConversations = false;
    _isLoadingMessages = false;
    _isLoadingMoreMessages = false;
    _isSearching = false;
    _searchSeq++;
    _activeConversationId = null;
    _lastMarkedReadId = null;
    _unreadDividerConversationId = null;
    _firstUnreadIncomingMessageId = null;
    _unreadDividerCount = 0;
    _errorMessage = null;
    _showingCachedData = false;
    _lastServerSyncAt = null;
    _searchResults = [];
    _activeTypingUser = null;
    _activeTypingUserId = null;
    _typingTimer?.cancel();
    _conversationCacheTimer?.cancel();
    _messageCacheTimer?.cancel();
    _authProviderRef = null;
    authProviderUserId = null;
    _incomingCallSub?.cancel();
    _callWaitingSub?.cancel();
    _callBusySub?.cancel();
    _callSyncSub?.cancel();
    _callCollisionSub?.cancel();
    _cancelRingingSub?.cancel();
    _callEndedSub?.cancel();
    _takeoverRequestSub?.cancel();
    _incomingCallSub = null;
    _callWaitingSub = null;
    _callBusySub = null;
    _callSyncSub = null;
    _callCollisionSub = null;
    _cancelRingingSub = null;
    _callEndedSub = null;
    _takeoverRequestSub = null;
    _callInProgress = false;
    _activeCallOnAnotherDevice = false;
    _notifiedMessageIds.clear();
    _liveLocationsByConversation.clear();
    _localGroupAvatarOverrides.clear();
    _loadedLocalGroupAvatars = false;
    activeGroupCalls.clear();
    onNewMessageNotification = null;
    onIncomingCall = null;
    onCallWaiting = null;
    onCallBusy = null;
    onActiveCallOnAnotherDevice = null;
    onCancelRinging = null;
    onKeySyncApprovalRequested = null;
    _authProviderRef = null;
    if (_keySyncSignalCallback != null) {
      _stompService.unsubscribeFromSignaling(_keySyncSignalCallback!);
      _keySyncSignalCallback = null;
    }
    if (_stompConnectCallback != null) {
      _stompService.removeOnConnectListener(_stompConnectCallback!);
      _stompConnectCallback = null;
    }
    _lastIncomingKeySyncPromptAt = null;
    _pendingKeySyncRequest = null;
    _ownKeySyncFingerprint = null;
    _retryingPendingDecrypt = false;
    _decryptingMessageIds.clear();
    _failedDecryptMessageIds.clear();
    _hasMissingServerE2eeKey = false;
    _e2eeKeySyncInProgress = false;
    _e2eeKeyStorageError = false;
    _stompService.disconnect();
    _callSignaling?.dispose();
    _callSignaling = null;
    E2eeService.instance.clearMemoryCaches();
    E2eeService.instance.clearKeySyncSessions();
    EncryptedMediaService.instance.clearMemoryCaches();
    PresenceService().clear();
    CallRegistry().clear();
    if (notify) {
      notifyListeners();
    }
  }

  void handleIncomingPrivateMessage(
    AuthProvider authProvider,
    MessageResponse message,
  ) {
    final known = _conversations.any((c) => c.id == message.conversationId);
    if (!known) {
      // Might be a new chat request — refresh both lists.
      fetchConversations(authProvider);
      fetchPendingRequests(authProvider);
    }

    handleChatEvent(authProvider, ChatEvent(ChatEventType.created, message));

    if (_activeConversationId == message.conversationId) {
      _typingTimer?.cancel();
      _activeTypingUser = null;
      final myId = authProvider.currentUserId?.trim() ?? '';
      if (myId.isNotEmpty && message.senderId != myId) {
        unawaited(markConversationRead(authProvider, message.conversationId));
      }
      notifyListeners();
    } else {
      final myId = authProvider.currentUserId?.trim() ?? '';
      final isSelf = myId.isNotEmpty && message.senderId == myId;
      final isFirstNotify =
          message.id.isEmpty || _notifiedMessageIds.add(message.id);
      if (_notifiedMessageIds.length > 200) {
        _notifiedMessageIds.remove(_notifiedMessageIds.first);
      }
      if (!isSelf && isFirstNotify) {
        onNewMessageNotification?.call(message);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 8. Chat Request Actions (accept / reject)
  // ---------------------------------------------------------------------------

  /// Incoming chat requests directed at the current user.
  /// Sourced from the dedicated GET /api/conversations/requests endpoint.
  List<ConversationResponse> pendingRequests(String currentUserId) =>
      _pendingRequests;

  Future<bool> acceptRequest(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/$conversationId/accept'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final updated = ConversationResponse.fromJson(
          json.decode(response.body),
        );
        // Move from pending list into accepted conversations.
        _pendingRequests.removeWhere((c) => c.id == conversationId);
        _upsertConversationAtTop(updated);
        _scheduleConversationCacheSave(authProvider);
        notifyListeners();
        return true;
      }
      debugPrint(
        'acceptRequest failed: ${response.statusCode} ${response.body}',
      );
      return false;
    } catch (e) {
      debugPrint('acceptRequest error: $e');
      return false;
    }
  }

  Future<bool> rejectRequest(
    AuthProvider authProvider,
    String conversationId,
  ) async {
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/$conversationId/reject'),
              headers: _headers(token),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 204) {
        _pendingRequests.removeWhere((c) => c.id == conversationId);
        _conversations.removeWhere((c) => c.id == conversationId);
        _scheduleConversationCacheSave(authProvider);
        notifyListeners();
        return true;
      }
      debugPrint(
        'rejectRequest failed: ${response.statusCode} ${response.body}',
      );
      return false;
    } catch (e) {
      debugPrint('rejectRequest error: $e');
      return false;
    }
  }
}
