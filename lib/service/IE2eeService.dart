import '../model/Response/ConversationResponse.dart';
import '../model/Response/MessageResponse.dart';
import '../provider/AuthProvider.dart';
import 'E2eeService.dart';

abstract class IE2eeService {
  Future<void> ensureIdentityKeyUploaded(AuthProvider authProvider);

  Future<String?> getOwnPublicKeyFingerprint(AuthProvider authProvider);

  Future<({bool hasMissingServerKey, int serverVersion, int localVersion})>
      getServerKeySyncStatus(
    AuthProvider authProvider, {
    bool forceRefresh = false,
  });

  Future<Map<String, dynamic>?> buildKeySyncRequest(
    AuthProvider authProvider, {
    required String deviceId,
    String? deviceName,
  });

  Future<Map<String, dynamic>?> approveAndBuildKeySyncBundle(
    AuthProvider authProvider, {
    required KeySyncApprovalRequest request,
    required String myDeviceId,
  });

  Future<KeySyncApprovalRequest?> parseKeySyncRequest(
    AuthProvider auth,
    Map<String, dynamic> decoded, {
    required String myDeviceId,
    Duration ttl = const Duration(minutes: 2),
  });

  Future<({bool keysImported, Map<String, dynamic>? replyPayload})>
      handleKeySyncSignal(
    AuthProvider auth,
    Map<String, dynamic> decoded, {
    required String myDeviceId,
  });

  Future<bool> reclaimActiveKeyOnServer(AuthProvider authProvider);

  void clearMemoryCaches();

  void clearKeySyncSessions();

  Future<MessageResponse> decryptMessage(
    AuthProvider authProvider,
    MessageResponse message, {
    ConversationResponse? conversation,
  });

  String? getCachedPlaintext(String userId, MessageResponse msg);

  void rememberPlaintext(String userId, MessageResponse msg, String plain);
}
