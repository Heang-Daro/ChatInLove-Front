import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/service/E2eeService.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('E2eeKeySync state and delegation tests', () {
    test('pendingKeySyncRequest returns null when expired or empty', () {
      final provider = ConversationProvider();
      expect(provider.pendingKeySyncRequest, isNull);
      expect(provider.hasMissingServerE2eeKey, isFalse);
      expect(provider.e2eeKeySyncInProgress, isFalse);
      expect(provider.e2eeKeyStorageError, isFalse);
      expect(provider.ownKeySyncFingerprint, isNull);
    });

    test('isMessageDecrypting and isMessageDecryptionFailed default to false', () {
      final provider = ConversationProvider();
      expect(provider.isMessageDecrypting('msg1'), isFalse);
      expect(provider.isMessageDecryptionFailed('msg1'), isFalse);
    });

    test('denyPendingKeySyncRequest clears pending request', () {
      final provider = ConversationProvider();
      final now = DateTime.now();
      final req = KeySyncApprovalRequest(
        requesterUserId: 'user-b',
        deviceId: 'dev-b',
        deviceName: 'Phone B',
        publicKey: 'pubkey-b',
        keyVersion: 1,
        fingerprint: '1234-5678-9012-3456',
        receivedAt: now,
        expiresAt: now.add(const Duration(minutes: 2)),
      );
      provider.debugSeedPendingKeySyncRequest(req);
      expect(provider.pendingKeySyncRequest, equals(req));

      provider.denyPendingKeySyncRequest();
      expect(provider.pendingKeySyncRequest, isNull);
    });
  });
}
