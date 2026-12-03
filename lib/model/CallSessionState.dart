enum CallLifecycleState {
  idle,
  outgoingRinging,
  incomingRinging,
  connecting,
  connected,
  reconnecting,
  ended,
}

extension CallLifecycleStateExt on CallLifecycleState {
  String get name {
    switch (this) {
      case CallLifecycleState.idle:
        return 'IDLE';
      case CallLifecycleState.outgoingRinging:
        return 'OUTGOING_RINGING';
      case CallLifecycleState.incomingRinging:
        return 'INCOMING_RINGING';
      case CallLifecycleState.connecting:
        return 'CONNECTING';
      case CallLifecycleState.connected:
        return 'CONNECTED';
      case CallLifecycleState.reconnecting:
        return 'RECONNECTING';
      case CallLifecycleState.ended:
        return 'ENDED';
    }
  }
}

class CallSessionState {
  final String callSessionId;
  final String conversationId;
  final String remoteUserId;
  final bool isVideo;
  final bool isCaller;
  CallLifecycleState state;
  String? statusReason;
  DateTime startTime;
  DateTime? connectedTime;
  DateTime? endTime;

  CallSessionState({
    required this.callSessionId,
    required this.conversationId,
    required this.remoteUserId,
    required this.isVideo,
    required this.isCaller,
    this.state = CallLifecycleState.idle,
    this.statusReason,
    DateTime? startTime,
  }) : startTime = startTime ?? DateTime.now();

  bool get isTerminal => state == CallLifecycleState.ended;
  bool get isActive =>
      state == CallLifecycleState.connecting ||
      state == CallLifecycleState.connected ||
      state == CallLifecycleState.reconnecting;
}
