import 'dart:async';

class WebCallNotificationEvent {
  final String action; // 'accept' | 'decline' | 'open'
  final Map<String, dynamic> payload;

  const WebCallNotificationEvent({
    required this.action,
    required this.payload,
  });
}

Stream<WebCallNotificationEvent> get onWebCallNotificationAction =>
    const Stream.empty();

Future<void> registerServiceWorker() async {}

Future<bool> requestWebPermission() async => false;

void showWebNotification(String title, String body, {String? tag}) {}

void showWebCallNotification({
  required String title,
  required String body,
  required String tag,
  required Map<String, dynamic> payload,
}) {}

void closeWebNotifications({String? tag}) {}
