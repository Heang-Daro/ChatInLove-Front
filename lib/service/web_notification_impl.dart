import 'dart:async';
// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

class WebCallNotificationEvent {
  final String action; // 'accept' | 'decline' | 'open'
  final Map<String, dynamic> payload;

  const WebCallNotificationEvent({
    required this.action,
    required this.payload,
  });
}

final StreamController<WebCallNotificationEvent> _callActionController =
    StreamController<WebCallNotificationEvent>.broadcast();

Stream<WebCallNotificationEvent> get onWebCallNotificationAction =>
    _callActionController.stream;

bool _swListenerBound = false;

Future<void> registerServiceWorker() async {
  try {
    final serviceWorker = html.window.navigator.serviceWorker;
    if (serviceWorker == null) return;

    if (!_swListenerBound) {
      _swListenerBound = true;
      serviceWorker.addEventListener('message', (html.Event evt) {
        try {
          final msgEvt = evt as html.MessageEvent;
          final raw = msgEvt.data;
          if (raw is! Map) return;
          final type = raw['type']?.toString() ?? '';
          if (type != 'CALL_NOTIFICATION_ACTION' &&
              type != 'NOTIFICATION_CLICKED' &&
              type != 'PENDING_CALL_RESULT') {
            return;
          }
          final action = (raw['action']?.toString() ?? 'open').toLowerCase();
          final rawPayload = raw['payload'];
          final payload = rawPayload is Map
              ? rawPayload.map((k, v) => MapEntry(k.toString(), v))
              : <String, dynamic>{};
          if (payload.isEmpty) return;
          _callActionController.add(
            WebCallNotificationEvent(action: action, payload: payload),
          );
        } catch (_) {}
      });
    }

    await serviceWorker.register('/firebase-messaging-sw.js');

    // Retrieve any pending call notification tapped while the PWA was closed.
    final reg = await serviceWorker.ready;
    reg.active?.postMessage(<String, dynamic>{'type': 'CONSUME_PENDING_CALL'});
  } catch (_) {
    // Optional on unsupported / restricted contexts.
  }
}

Future<bool> requestWebPermission() async {
  try {
    final permission = html.Notification.permission;
    if (permission == 'granted') return true;
    if (permission == 'denied') return false;

    final result = await html.Notification.requestPermission();
    return result == 'granted';
  } catch (_) {
    return false;
  }
}

void showWebNotification(String title, String body, {String? tag}) {
  try {
    if (html.Notification.permission != 'granted') return;
    html.Notification(
      title,
      body: body,
      icon: '/icons/Icon-192.png',
      tag: (tag != null && tag.isNotEmpty) ? tag : 'in-love-chat',
    );
  } catch (_) {}
}

void showWebCallNotification({
  required String title,
  required String body,
  required String tag,
  required Map<String, dynamic> payload,
}) {
  try {
    if (html.Notification.permission != 'granted') return;
    final sw = html.window.navigator.serviceWorker;
    if (sw != null) {
      sw.ready.then((reg) {
        final active = reg.active;
        if (active != null) {
          active.postMessage(<String, dynamic>{
            'type': 'SHOW_INCOMING_CALL_NOTIFICATION',
            'title': title,
            'body': body,
            'tag': tag,
            'payload': payload,
          });
          return;
        }
        showWebNotification(title, body, tag: tag);
      }).catchError((_) {
        showWebNotification(title, body, tag: tag);
      });
      return;
    }
    showWebNotification(title, body, tag: tag);
  } catch (_) {}
}

void closeWebNotifications({String? tag}) {
  try {
    final sw = html.window.navigator.serviceWorker;
    if (sw == null) return;
    final msg = <String, dynamic>{
      'type': 'CLOSE_CALL_NOTIFICATIONS',
      if (tag != null && tag.isNotEmpty) 'tag': tag,
    };
    sw.controller?.postMessage(msg);
    sw.ready.then((reg) {
      reg.active?.postMessage(msg);
    }).catchError((_) {});
  } catch (_) {}
}
