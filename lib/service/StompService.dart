import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:stomp_dart_client/stomp.dart';
import 'package:stomp_dart_client/stomp_config.dart';
import 'package:stomp_dart_client/stomp_frame.dart';
import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'CallDeviceIdentity.dart';
import 'IStompService.dart';
import 'PresenceService.dart';

class StompService implements IStompService {
  static final StompService _instance = StompService._internal();

  factory StompService() => _instance;

  StompService._internal();

  StompClient? _stompClient;
  bool _isConnected = false;

  Function(MessageResponse message)? _onPrivateMessageReceived;

  /// Extra listeners (e.g. the offline repository) that want to see every
  /// incoming message without replacing the primary callback.
  final List<Function(MessageResponse message)> _incomingMessageListeners = [];
  final List<VoidCallback> _onConnectListeners = [];

  final Map<String, Function(MessageResponse)> _activeConversationSubscriptions = {};
  final Map<String, Function(Map<String, dynamic>)> _activeTypingSubscriptions = {};
  final Map<String, Function(Map<String, dynamic>)>
      _activeLiveLocationSubscriptions = {};
  final Map<String, Function(Map<String, dynamic>)>
      _activeReadSubscriptions = {};
  final Map<String, Function(Map<String, dynamic>)>
      _activeReactionSubscriptions = {};

  final List<VoidCallback> _pendingSubscriptions = [];
  final List<VoidCallback> _pendingSignals = [];

  bool get isConnected => _isConnected;

  /// Registers an additional listener for incoming messages.
  void addIncomingMessageListener(Function(MessageResponse message) listener) {
    if (!_incomingMessageListeners.contains(listener)) {
      _incomingMessageListeners.add(listener);
    }
  }

  /// Removes a listener that was added with [addIncomingMessageListener].
  void removeIncomingMessageListener(
      Function(MessageResponse message) listener) {
    _incomingMessageListeners.remove(listener);
  }

  /// Registers a callback invoked each time STOMP finishes connecting (including
  /// reconnects). Fires immediately if already connected.
  void addOnConnectListener(VoidCallback listener) {
    if (!_onConnectListeners.contains(listener)) {
      _onConnectListeners.add(listener);
    }
    if (_isConnected && _stompClient != null) {
      listener();
    }
  }

  void removeOnConnectListener(VoidCallback listener) {
    _onConnectListeners.remove(listener);
  }

  /// Forwards a message to the primary callback and to every extra listener.
  void _notifyIncoming(MessageResponse message) {
    _onPrivateMessageReceived?.call(message);
    for (final listener in List.of(_incomingMessageListeners)) {
      try {
        listener(message);
      } catch (e) {
        debugPrint('Error in incoming message listener: $e');
      }
    }
  }

  @override
  void connect(
    AuthProvider authProvider, {
    Function(MessageResponse message)? onMessageReceived,
    Function(Map<String, dynamic> typingData)? onTypingReceived,
  }) {
    _onPrivateMessageReceived = onMessageReceived;

    if (_isConnected && _stompClient != null) return;

    // Never keep two live clients. If a previous client is still handshaking
    // or auto-reconnecting (initSocket is called from several screens), it
    // holds its own /user/queue/signal subscription and every frame would be
    // delivered twice. Deactivate it before creating a replacement.
    if (_stompClient != null) {
      debugPrint('STOMP replacing existing (not-yet-connected) client.');
      try {
        _stompClient!.deactivate();
      } catch (_) {}
      _stompClient = null;
      _isConnected = false;
      _liveSignalSubscriptions.clear();
      _liveGroupCallSubscriptions.clear();
    }

    final token = authProvider.accessToken;
    if (token == null) {
      debugPrint('STOMP Connection failed: No access token available.');
      return;
    }

    final wsUrl = '$SOCKET_URL/chat';

    _stompClient = StompClient(
      config: StompConfig(
        url: wsUrl,
        reconnectDelay: const Duration(seconds: 3),
        onConnect: (StompFrame frame) {
          _isConnected = true;
          debugPrint('>>> STOMP SOCKET CONNECTED SUCCESSFULLY TO $wsUrl! <<<');

          // 1. Subscribe to private queue
          _stompClient?.subscribe(
            destination: '/user/queue/private',
            callback: (StompFrame frame) {
              if (frame.body != null) {
                try {
                  final data = json.decode(frame.body!);
                  debugPrint('>>> PRIVATE QUEUE MESSAGE RECEIVED: ${frame.body} <<<');
                  _notifyIncoming(MessageResponse.fromJson(data));
                } catch (e) {
                  debugPrint('Error parsing private queue message: $e');
                }
              }
            },
          );

          // 1.5. Subscribe to global user conversation queue
          subscribeToUserInbox((message) {
            _notifyIncoming(message);
          });

          // 1.8. Subscribe to presence broadcasts
          _doSubscribePresence();

          // 2. Re-bind active conversation topic subscriptions
          _activeConversationSubscriptions.forEach((id, callback) {
            _doSubscribeConversation(id, callback);
          });

          // 3. Re-bind active typing topic subscriptions
          _activeTypingSubscriptions.forEach((id, callback) {
            _doSubscribeTyping(id, callback);
          });

          // 3.5. Re-bind active live location subscriptions
          _activeLiveLocationSubscriptions.forEach((id, callback) {
            _doSubscribeLiveLocation(id, callback);
          });

          // 3.6. Re-bind active read-receipt subscriptions
          _activeReadSubscriptions.forEach((id, callback) {
            _doSubscribeReadReceipts(id, callback);
          });

          // 4. Flush any pending subscriptions
          final pending = List<VoidCallback>.from(_pendingSubscriptions);
          _pendingSubscriptions.clear();
          for (var sub in pending) {
            sub();
          }

          // 4.5. Flush any pending WebRTC signals
          final pendingSigs = List<VoidCallback>.from(_pendingSignals);
          _pendingSignals.clear();
          for (var sig in pendingSigs) {
            try {
              sig();
            } catch (e) {
              debugPrint('Error sending pending signal: $e');
            }
          }

          // 5. Re-subscribe to the signal queue if any callback was registered
          //    (handles reconnects — without this, incoming calls stop arriving
          //    after a STOMP reconnect because the subscription is lost).
          _liveSignalSubscriptions.clear();
      _liveGroupCallSubscriptions.clear();
          for (final sigCb in List.of(_signalingCallbacks)) {
            _subscribeSignal(sigCb);
          }

          for (final cb in List.of(_onConnectListeners)) {
            try {
              cb();
            } catch (e) {
              debugPrint('Error in STOMP onConnect listener: $e');
            }
          }
        },
        onWebSocketError: (error) {
          _isConnected = false;
          debugPrint('STOMP WebSocket Error: $error');
        },
        onStompError: (frame) {
          _isConnected = false;
          debugPrint('STOMP Protocol Error: ${frame.body}');
        },
        onDisconnect: (frame) {
          _isConnected = false;
          debugPrint('STOMP Disconnected');
        },
        stompConnectHeaders: {'Authorization': 'Bearer $token'},
        webSocketConnectHeaders: {'Authorization': 'Bearer $token'},
      ),
    );

    _stompClient?.activate();
  }

  void _doSubscribeConversation(String conversationId, Function(MessageResponse) onMessage) {
    if (_stompClient == null || !_isConnected) return;
    _stompClient!.subscribe(
      destination: '/topic/conversations/$conversationId',
      callback: (StompFrame frame) {
        if (frame.body != null) {
          try {
            final data = json.decode(frame.body!);
            if (data is Map) {
              final map = Map<String, dynamic>.from(data);
              final typeStr = (map['eventType'] ?? map['type'] ?? '')
                  .toString()
                  .toUpperCase();
              if (typeStr == 'MESSAGE_REACTION') {
                _activeReactionSubscriptions[conversationId]?.call(map);
                return;
              }
              if ((typeStr == 'READ' ||
                      typeStr == 'MESSAGES_READ' ||
                      typeStr == 'MESSAGE_READ') &&
                  !map.containsKey('content')) {
                _activeReadSubscriptions[conversationId]?.call(map);
                return;
              }
            }
            debugPrint('>>> WEBSOCKET ROOM MESSAGE RECEIVED FOR $conversationId: ${frame.body} <<<');
            onMessage(MessageResponse.fromJson(data));
          } catch (e) {
            debugPrint('Error parsing conversation message: $e');
          }
        }
      },
    );
  }

  void subscribeToConversation(String conversationId, Function(MessageResponse) onMessage) {
    _activeConversationSubscriptions[conversationId] = onMessage;
    if (_isConnected && _stompClient != null) {
      _doSubscribeConversation(conversationId, onMessage);
    } else {
      _pendingSubscriptions.add(() => _doSubscribeConversation(conversationId, onMessage));
    }
  }

  void _doSubscribePresence() {
    if (_stompClient == null || !_isConnected) return;
    _stompClient!.subscribe(
      destination: '/topic/presence',
      callback: (StompFrame frame) {
        if (frame.body != null) {
          try {
            final data = json.decode(frame.body!) as Map<String, dynamic>;
            debugPrint('>>> PRESENCE FRAME RECEIVED: ${frame.body} <<<');
            PresenceService().updateFromMap(data);
          } catch (e) {
            debugPrint('Error parsing presence frame: $e');
          }
        }
      },
    );
  }

  void _doSubscribeTyping(String conversationId, Function(Map<String, dynamic>) onTyping) {
    if (_stompClient == null || !_isConnected) return;
    _stompClient!.subscribe(
      destination: '/topic/conversations/$conversationId/typing',
      callback: (StompFrame frame) {
        if (frame.body != null) {
          try {
            final data = json.decode(frame.body!) as Map<String, dynamic>;
            onTyping(data);
          } catch (e) {
            debugPrint('Error parsing typing notification: $e');
          }
        }
      },
    );
  }

  void subscribeToTyping(String conversationId, Function(Map<String, dynamic>) onTyping) {
    _activeTypingSubscriptions[conversationId] = onTyping;
    if (_isConnected && _stompClient != null) {
      _doSubscribeTyping(conversationId, onTyping);
    } else {
      _pendingSubscriptions.add(() => _doSubscribeTyping(conversationId, onTyping));
    }
  }

  void sendTypingEvent(String conversationId, {bool isTyping = true}) {
    if (_isConnected && _stompClient != null) {
      _stompClient!.send(
        destination: '/app/chat.typing/$conversationId',
        body: json.encode({'isTyping': isTyping}),
      );
    }
  }

  void subscribeToReactions(
    String conversationId,
    Function(Map<String, dynamic>) onReaction,
  ) {
    _activeReactionSubscriptions[conversationId] = onReaction;
  }

  void _doSubscribeLiveLocation(
    String conversationId,
    Function(Map<String, dynamic>) onEvent,
  ) {
    if (_stompClient == null || !_isConnected) return;
    _stompClient!.subscribe(
      destination: '/topic/conversations/$conversationId/live-location',
      callback: (StompFrame frame) {
        if (frame.body != null) {
          try {
            final data = json.decode(frame.body!) as Map<String, dynamic>;
            onEvent(data);
          } catch (e) {
            debugPrint('Error parsing live location event: $e');
          }
        }
      },
    );
  }

  void subscribeToLiveLocation(
    String conversationId,
    Function(Map<String, dynamic>) onEvent,
  ) {
    _activeLiveLocationSubscriptions[conversationId] = onEvent;
    if (_isConnected && _stompClient != null) {
      _doSubscribeLiveLocation(conversationId, onEvent);
    } else {
      _pendingSubscriptions.add(
        () => _doSubscribeLiveLocation(conversationId, onEvent),
      );
    }
  }

  void _doSubscribeReadReceipts(
    String conversationId,
    Function(Map<String, dynamic>) onRead,
  ) {
    if (_stompClient == null || !_isConnected) return;
    _stompClient!.subscribe(
      destination: '/topic/conversations/$conversationId/read',
      callback: (StompFrame frame) {
        if (frame.body != null) {
          try {
            final data = json.decode(frame.body!) as Map<String, dynamic>;
            onRead(data);
          } catch (e) {
            debugPrint('Error parsing read receipt event: $e');
          }
        }
      },
    );
  }

  void subscribeToReadReceipts(
    String conversationId,
    Function(Map<String, dynamic>) onRead,
  ) {
    _activeReadSubscriptions[conversationId] = onRead;
    if (_isConnected && _stompClient != null) {
      _doSubscribeReadReceipts(conversationId, onRead);
    } else {
      _pendingSubscriptions.add(
        () => _doSubscribeReadReceipts(conversationId, onRead),
      );
    }
  }

  void sendLiveLocationUpdate(
    String conversationId, {
    required String sessionId,
    required double latitude,
    required double longitude,
    double? heading,
    double? speed,
    String? label,
  }) {
    if (!_isConnected || _stompClient == null) return;
    final body = <String, dynamic>{
      'sessionId': sessionId,
      'latitude': latitude,
      'longitude': longitude,
      if (heading != null) 'heading': heading,
      if (speed != null) 'speed': speed,
      if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
    };
    _stompClient!.send(
      destination: '/app/chat.live-location/$conversationId',
      body: json.encode(body),
    );
  }

  // NEW: Added method to send messages easily from Flutter UI
  void sendMessage(
    String conversationId,
    String content, {
    MessageType? type,
    bool isEncrypted = false,
    String? encryptionAlgorithm,
    int? senderKeyVersion,
    String? encryptionIv,
    Map<String, dynamic>? metadata,
  }) {
    if (_isConnected && _stompClient != null) {
      if (isEncrypted && content.length > 65536) {
        debugPrint(
          'Cannot send STOMP message: encrypted content exceeds 65,536 chars.',
        );
        return;
      }
      final bodyMap = <String, dynamic>{'content': content};
      if (type != null) {
        bodyMap['type'] = type.name.toUpperCase();
        bodyMap['messageType'] = type.name.toUpperCase();
      }
      if (metadata != null && metadata.isNotEmpty) {
        bodyMap['metadata'] = metadata;
      }
      if (isEncrypted) {
        bodyMap['isEncrypted'] = true;
        if (encryptionAlgorithm != null) {
          bodyMap['encryptionAlgorithm'] = encryptionAlgorithm;
        }
        if (senderKeyVersion != null) {
          bodyMap['senderKeyVersion'] = senderKeyVersion;
        }
        if (encryptionIv != null) {
          bodyMap['encryptionIv'] = encryptionIv;
        }
      }
      final encoded = json.encode(bodyMap);
      if (utf8.encode(encoded).length > 128 * 1024) {
        debugPrint(
          'Cannot send STOMP message: encoded payload exceeds 128 KB limit.',
        );
        return;
      }
      _stompClient!.send(
        destination: '/app/chat.send/$conversationId',
        body: encoded,
      );
      debugPrint('>>> SENT MESSAGE TO /app/chat.send/$conversationId (type: ${type?.name}, encrypted: $isEncrypted) <<<');
    } else {
      debugPrint('Cannot send message: STOMP client is not connected.');
    }
  }

  void subscribeToUserInbox(Function(MessageResponse) onNewMessage) {
    void doSubscribe() {
      if (_stompClient == null || !_isConnected) return;
      _stompClient!.subscribe(
        destination: '/user/queue/conversations',
        callback: (StompFrame frame) {
          if (frame.body != null) {
            try {
              final data = json.decode(frame.body!);
              debugPrint('>>> GLOBAL USER INBOX MESSAGE RECEIVED: ${frame.body} <<<');
              onNewMessage(MessageResponse.fromJson(data));
            } catch (e) {
              debugPrint('Error parsing global inbox message: $e');
            }
          }
        },
      );
    }

    if (_isConnected && _stompClient != null) {
      doSubscribe();
    } else {
      _pendingSubscriptions.add(doSubscribe);
    }
  }

  void disconnect() {
    _stompClient?.deactivate();
    _isConnected = false;
    _stompClient = null;
    _onPrivateMessageReceived = null;
    _pendingSubscriptions.clear();
    _pendingSignals.clear();
    _onConnectListeners.clear();
    _activeConversationSubscriptions.clear();
    _activeTypingSubscriptions.clear();
    _activeLiveLocationSubscriptions.clear();
    _activeReadSubscriptions.clear();
    _signalingCallbacks.clear();
    _liveSignalSubscriptions.clear();
    _liveGroupCallSubscriptions.clear();
    debugPrint('STOMP client deactivated and cleaned up.');
  }

  // ── WebRTC signaling ───────────────────────────────────────────────────────

  /// The active signaling callbacks — stored so they are re-registered on
  /// reconnect.
  ///
  /// A list is used because several services listen on the same queue (the
  /// 1-on-1 call service AND the group call service). Keeping only a single
  /// callback meant a group call silently disabled 1-on-1 call signalling.
  final List<Function(StompFrame)> _signalingCallbacks = [];

  /// Callbacks that currently have a live broker subscription mapped to their
  /// STOMP unsubscribe function. Used to avoid duplicate subscriptions and to
  /// actually unsubscribe when a call service tears down.
  final Map<Function(StompFrame), dynamic> _liveSignalSubscriptions = {};
  final Map<Function(StompFrame), dynamic> _liveGroupCallSubscriptions = {};

  /// Subscribe to incoming WebRTC signaling messages on /user/queue/signal.
  /// Storing the callback ensures it is re-subscribed automatically after a
  /// STOMP reconnection (which previously caused the 1-on-1 incoming call to
  /// stop arriving after the first reconnect).
  void subscribeToSignaling(Function(StompFrame) onFrame) {
    if (!_signalingCallbacks.contains(onFrame)) {
      _signalingCallbacks.add(onFrame);
    }
    // If the socket is not connected yet, the onConnect handler subscribes
    // every registered callback — so nothing to do here.
    _subscribeSignal(onFrame);
  }

  void _subscribeSignal(Function(StompFrame) onFrame) {
    if (_stompClient == null || !_isConnected) return;
    if (_liveSignalSubscriptions.containsKey(onFrame)) return;
    final unsub = _stompClient!.subscribe(
      destination: '/user/queue/signal',
      callback: onFrame,
    );
    _liveSignalSubscriptions[onFrame] = unsub;
  }

  /// Remove a signaling subscriber (e.g. when a call service is disposed).
  void unsubscribeFromSignaling(Function(StompFrame) onFrame) {
    _signalingCallbacks.remove(onFrame);
    final unsub = _liveSignalSubscriptions.remove(onFrame);
    if (unsub is Function) {
      try {
        unsub();
      } catch (_) {}
    }
  }

  /// Subscribe to group call events on a conversation's /call topic.
  /// Used to receive GROUP_CALL_STARTED broadcasts.
  void subscribeToGroupCallTopic(
      String conversationId, Function(StompFrame) onFrame) {
    void doSub() {
      if (_stompClient == null || !_isConnected) return;
      if (_liveGroupCallSubscriptions.containsKey(onFrame)) return;
      final unsub = _stompClient!.subscribe(
        destination: '/topic/conversations/$conversationId/call',
        callback: onFrame,
      );
      _liveGroupCallSubscriptions[onFrame] = unsub;
    }
    if (_isConnected && _stompClient != null) {
      doSub();
    } else {
      _pendingSubscriptions.add(doSub);
    }
  }

  /// Unsubscribe a group call topic listener when the group call ends.
  void unsubscribeFromGroupCallTopic(Function(StompFrame) onFrame) {
    final unsub = _liveGroupCallSubscriptions.remove(onFrame);
    if (unsub is Function) {
      try {
        unsub();
      } catch (_) {}
    }
  }

  /// Forward a 1-to-1 signaling payload to [targetUserId] via STOMP.
  void sendSignal(String targetUserId, Map<String, dynamic> payload) {
    void doSend() {
      if (_stompClient == null || !_isConnected) return;
      _stompClient!.send(
        destination: '/app/signal/$targetUserId',
        body: json.encode(_withDeviceIdentity(payload)),
      );
    }

    if (_isConnected && _stompClient != null) {
      doSend();
    } else {
      debugPrint('[Signaling] STOMP not connected — queuing signal for $targetUserId');
      _pendingSignals.add(doSend);
    }
  }

  /// Broadcast a group call event to all members of [conversationId].
  void sendGroupSignal(String conversationId, Map<String, dynamic> payload) {
    void doSend() {
      if (_stompClient == null || !_isConnected) return;
      _stompClient!.send(
        destination: '/app/signal/group/$conversationId',
        body: json.encode(_withDeviceIdentity(payload)),
      );
    }

    if (_isConnected && _stompClient != null) {
      doSend();
    } else {
      debugPrint('[Signaling] STOMP not connected — queuing group signal for $conversationId');
      _pendingSignals.add(doSend);
    }
  }

  Future<void> sendCallAction(String action, String sessionId,
      {Map<String, dynamic>? payload}) async {
    if (_stompClient == null || !_isConnected) {
      debugPrint('[Signaling] STOMP not connected — cannot send call action');
      return;
    }
    await CallDeviceIdentity.getOrCreate();
    final body = _withDeviceIdentity(<String, dynamic>{
      'callSessionId': sessionId,
      'callId': sessionId,
      ...?payload,
    });
    _stompClient!.send(
      destination: '/app/call.$action',
      body: json.encode(body),
    );
  }
}

Map<String, dynamic> _withDeviceIdentity(Map<String, dynamic> payload) {
  final copy = Map<String, dynamic>.from(payload);
  final deviceId = CallDeviceIdentity.cachedId;
  if (deviceId.isNotEmpty) copy['deviceId'] = deviceId;
  return copy;
}