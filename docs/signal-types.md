# STOMP Destinations & Signal Type Inventory

Generated from `lib/` on branch `security/frontend-round1-2` to assist the backend team with WebSocket/STOMP subscription authorization and signal relay allowlisting.

---

## 1. STOMP Destinations

### Outbound (`@MessageMapping` / `/app/...`)

| Destination Pattern | Sender Method | Purpose | Source |
| :--- | :--- | :--- | :--- |
| `/app/chat.send/{conversationId}` | `StompService.sendMessage` | Send chat message (`content`, optional `type`, `messageType`, `metadata`, E2EE fields) | `lib/service/StompService.dart` |
| `/app/chat.typing/{conversationId}` | `StompService.sendTypingEvent` | Send typing indicator (`{"isTyping": bool}`) | `lib/service/StompService.dart` |
| `/app/chat.live-location/{conversationId}` | `StompService.sendLiveLocationUpdate` | Send live-location coordinate/session updates | `lib/service/StompService.dart` |
| `/app/signal/{targetUserId}` | `StompService.sendSignal` | 1-to-1 WebRTC signaling, group peer offers/answers/ICE, self-routed call sync & E2EE key sync | `lib/service/StompService.dart` |
| `/app/signal/group/{conversationId}` | `StompService.sendGroupSignal` | Broadcast group call lifecycle events to conversation members | `lib/service/StompService.dart` |
| `/app/call.{action}` | `StompService.sendCallAction` | Defined helper (`callSessionId`, `callId`); **currently unused** by client call flows (client uses REST `/api/calls/...`) | `lib/service/StompService.dart` |

### Inbound Subscriptions

| Destination Pattern | Subscriber Method | Purpose | Source |
| :--- | :--- | :--- | :--- |
| `/user/queue/private` | `StompService.connect` | Private incoming `MessageResponse` delivery | `lib/service/StompService.dart` |
| `/user/queue/conversations` | `StompService.subscribeToUserInbox` | Global user conversation/message updates | `lib/service/StompService.dart` |
| `/user/queue/signal` | `StompService.subscribeToSignaling` | Direct/group call signaling, server call events, E2EE key sync signals | `lib/service/StompService.dart` |
| `/topic/presence` | `StompService._doSubscribePresence` | Global online/last-seen presence updates | `lib/service/StompService.dart` |
| `/topic/conversations/{conversationId}` | `StompService.subscribeToConversation` | Room `MessageResponse` broadcasts (and fallback `READ` events) | `lib/service/StompService.dart` |
| `/topic/conversations/{conversationId}/typing` | `StompService.subscribeToTyping` | Conversation typing events | `lib/service/StompService.dart` |
| `/topic/conversations/{conversationId}/live-location` | `StompService.subscribeToLiveLocation` | Live location tracking updates in a conversation | `lib/service/StompService.dart` |
| `/topic/conversations/{conversationId}/read` | `StompService.subscribeToReadReceipts` | Conversation read receipts | `lib/service/StompService.dart` |
| `/topic/conversations/{conversationId}/call` | `StompService.subscribeToGroupCallTopic` | Group call broadcasts (`GROUP_CALL_STARTED`, `JOIN_CALL`, `LEAVE_CALL`, `CALL_HANGUP`) | `lib/service/StompService.dart` |

---

## 2. Client-Sent Signal `type` Strings

### Via `StompService.sendSignal` (`/app/signal/{targetUserId}`)

| `type` | Target | Usage & Source |
| :--- | :--- | :--- |
| `CALL_OFFER` | Remote user | Initiate 1-on-1 call offer (`CallSignalingService.startCall`) |
| `CALL_ANSWER` | Remote user | Answer 1-on-1 or group call offer (`CallSignalingService.answerCall`, `GroupCallSignalingService._handleOffer`) |
| `ICE_CANDIDATE` | Remote user | Trickle ICE candidate in 1-on-1 or group call (`CallSignalingService._createPeerConnection`, `GroupCallSignalingService._createPeerConnection`) |
| `CALL_REJECT` | Remote user | Reject incoming 1-on-1 call (`CallSignalingService.rejectCall`) |
| `CALL_CANCEL` | Remote user | Cancel outgoing 1-on-1 ring before answer (`CallSignalingService._sendEndSignalToPeer`) |
| `CALL_HANGUP` | Remote user | End active 1-on-1 call (`CallSignalingService._sendEndSignalToPeer`) |
| `CALL_HEARTBEAT` | Remote user | Periodic keepalive while 1-on-1 or group call is connected (`CallSignalingService._startHeartbeat`, `GroupCallSignalingService._startHeartbeat`) |
| `CALL_RENEGOTIATE` | Remote user | Mid-call ICE restart, video upgrade, ring-retry offer, or group peer renegotiation (`CallSignalingService`, `GroupCallSignalingService._renegotiate`, `_handleOffer`) |
| `CALL_STATE_SYNC` | Self (`localUserId`) | Sync active call state to sibling devices (`CallSignalingService.startCall`) |
| `CALL_TAKEOVER_RESPONSE` | Self (`localUserId`) | Approve/deny call takeover request (`CallSignalingService.respondToTakeover`) |
| `ping` | Remote user | Legacy keepalive check (`CallSignalingService.sendPing`) |
| `end-call` | Remote user | Explicit session end (`CallSignalingService.sendEndCall`) |
| `VIDEO_STATE` | Remote participant | Notify group peer of camera toggle (`GroupCallSignalingService._sendVideoState`) |
| `LEAVE_CALL` | Remote participant | Notify group peers when leaving (`GroupCallSignalingService.leave`) |
| `CANCEL_RINGING` | Invited member | Caller cancels group ring if leaving alone (`GroupCallSignalingService.leave`) |
| `DECLINE_CALL` | Caller user | Decline group call invite (`IncomingGroupCallScreen._decline`, `CallKitService._handleCallDecline`) |
| `E2EE_KEY_SYNC_REQUEST` | Self (`localUserId`) | Request E2EE key bundle from user's own sibling devices (`E2eeService.buildKeySyncRequest` via `ConversationProvider`) |
| `E2EE_KEY_SYNC_BUNDLE` | Self (`localUserId`) | Encrypted E2EE keyring bundle sent to requesting sibling device after user approval (`E2eeService._encryptKeyBundleForPeer` via `ConversationProvider`) |

### Via `StompService.sendGroupSignal` (`/app/signal/group/{conversationId}`)

| `type` | Usage & Source |
| :--- | :--- |
| `GROUP_CALL_STARTED` | Start a group call broadcast (`GroupCallSignalingService.startCall`) |
| `JOIN_CALL` | Broadcast participant joining an active group call (`GroupCallSignalingService.joinExistingCall`) |
| `LEAVE_CALL` | Broadcast participant leaving an active group call (`GroupCallSignalingService.leave`) |

### Via `StompService.sendCallAction` (`/app/call.{action}`)

- **None currently emitted**: `StompService.sendCallAction` has zero callers in `lib/`; accept/reject/hangup call actions go through REST endpoints under `/api/calls/...` and `/api/groups/calls/...`.

---

## 3. Signal `type` Strings Expected to RECEIVE from Server ONLY

These types are handled when received (typically on `/user/queue/signal` or `/topic/conversations/...`), **never** sent by the Flutter client:

- `INCOMING_CALL` — Server push/STOMP pre-ring notification (`CallSignalingService._processSignalMap`)
- `CALL_SESSION_CREATED` — Server-assigned session id & ringing status ack (`CallSignalingService`, `GroupCallSignalingService`)
- `CALL_RINGING`, `CALLEE_RINGING`, `CALL_DELIVERED`, `RINGING` — Callee ringing delivery status (`CallSignalingService`)
- `USER_OFFLINE`, `CALLEE_OFFLINE`, `CALL_USER_OFFLINE`, `CALL_UNAVAILABLE` — Unreachable callee notice (`CallSignalingService`)
- `CALL_MERGED_ACTIVE` — Multi-device call merge notification (`CallSignalingService`)
- `CALL_TAKEOVER_REQUEST`, `CALL_TAKEOVER_PENDING`, `CALL_TAKEOVER_RESULT` — Device takeover lifecycle (`CallSignalingService`)
- `CALL_TIMEOUT`, `MISSED_CALL` — Ring timeout / missed call notice (`CallSignalingService`)
- `COLLISION_AUTO_ACCEPT` — Simultaneous mutual call resolution (`CallSignalingService`)
- `PONG` — Heartbeat / pulse reply (`CallSignalingService`)
- `CALL_STILL_ACTIVE` — Reconnect recovery reminder (`CallSignalingService`)
- `CALL_ENDED`, `CALL-ENDED`, `END_CALL`, `END-CALL` — Server call termination (`CallSignalingService`, `GroupCallSignalingService`)
- `CALL_ANSWER_REJECTED` — Lost multi-device answer race (`CallSignalingService`)
- `CALL_REJECTED_BUSY`, `ACCOUNT_BUSY_ON_ANOTHER_DEVICE`, `CALL_BUSY` — Busy rejection notices (`CallSignalingService`, `GroupCallSignalingService`)
- `CALL_CANCELLED` — Server cancel alias (`CallSignalingService`)
- *(Note on conversation message events)*: `READ`, `MESSAGES_READ`, `MESSAGE_READ` may arrive on `/topic/conversations/{conversationId}` / `/read` (`StompService._doSubscribeConversation`).
