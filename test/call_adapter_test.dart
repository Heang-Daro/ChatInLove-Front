import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/service/notification/CallNotificationAdapter.dart';
import 'package:love_in_chat/service/notification/call_notification_stub.dart';

void main() {
  group('Call Notification Adapter Tests', () {
    test('StubCallNotificationAdapter instantiates and implements CallNotificationAdapter', () async {
      final adapter = createAdapter();
      expect(adapter, isA<CallNotificationAdapter>());

      // Verifying default stub operations do not throw
      await adapter.requestPermissions();
      final token = await adapter.getPushToken();
      expect(token, isNull);

      await adapter.showIncomingCall({});
      await adapter.endAllCalls();
    });
  });
}
