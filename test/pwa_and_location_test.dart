import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/service/CallOverlayController.dart';
import 'package:love_in_chat/service/CallRegistry.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import 'package:love_in_chat/service/DeviceLocationService.dart';
import 'package:love_in_chat/service/StompService.dart';
import 'package:love_in_chat/service/notification/WebCallNotificationAdapter.dart';
import 'package:love_in_chat/service/web_notification.dart' as web_notif;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CallRegistry().clear();
    CallOverlayController.closeCall();
  });

  test(
    'WebCallNotificationAdapter routes push offer to IncomingCall UI without auto-answering CallOverlayController',
    () async {
      final signaling = CallSignalingService(
        stomp: StompService(),
        localUserId: 'user-callee',
      );
      final receivedOffers = <Map<String, dynamic>>[];
      final sub = signaling.onIncomingCall.stream.listen(receivedOffers.add);

      final adapter = WebCallNotificationAdapter()
        ..debugSignalingService = signaling;

      await adapter.showIncomingCall({
        'type': 'CALL_OFFER',
        'callSessionId': 'sess-pwa-1',
        'conversationId': 'conv-1',
        'fromUserId': 'user-caller',
        'callerName': 'Alice',
        'callType': 'AUDIO',
        'sdp': {'type': 'offer', 'sdp': 'v=0...'},
      });

      await Future<void>.delayed(Duration.zero);

      expect(CallOverlayController.isShowing, isFalse);
      expect(receivedOffers, hasLength(1));
      expect(receivedOffers.first['callSessionId'], equals('sess-pwa-1'));

      await sub.cancel();
      signaling.dispose();
    },
  );

  test(
    'LocationFetchOutcome and WebCallNotificationEvent expose structured state cleanly',
    () {
      const disabledOutcome = LocationFetchOutcome(
        failureReason: LocationFailureReason.serviceDisabled,
      );
      expect(disabledOutcome.isSuccess, isFalse);
      expect(
        disabledOutcome.failureReason,
        equals(LocationFailureReason.serviceDisabled),
      );

      const notifEvent = web_notif.WebCallNotificationEvent(
        action: 'decline',
        payload: {'callSessionId': 'sess-2'},
      );
      expect(notifEvent.action, equals('decline'));
      expect(notifEvent.payload['callSessionId'], equals('sess-2'));
    },
  );
}
