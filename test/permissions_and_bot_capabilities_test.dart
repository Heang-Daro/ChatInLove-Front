import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/model/Response/BotResponse.dart';
import 'package:love_in_chat/model/Response/ConversationMemberResponse.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import 'package:love_in_chat/util/BotBadge.dart';
import 'package:love_in_chat/util/conversation_permission_policy.dart';

void main() {
  group('ConversationPermissions', () {
    test('defaults all permissions to true when missing/null', () {
      final conv = ConversationResponse.fromJson({
        'id': 'c1',
        'type': 'PRIVATE',
        'members': [],
      });
      expect(conv.permissions.canSendMessages, isTrue);
      expect(conv.permissions.canSendFiles, isTrue);
      expect(conv.permissions.canSendVoice, isTrue);
      expect(conv.permissions.canStartCalls, isTrue);
      expect(conv.permissions.isBotConversation, isFalse);
      expect(conv.permissions.isOfficial, isFalse);
    });

    test('parses explicit permissions object from backend', () {
      final conv = ConversationResponse.fromJson({
        'id': 'c2',
        'type': 'PRIVATE',
        'members': [],
        'permissions': {
          'canSendMessages': true,
          'canSendFiles': true,
          'canSendVoice': false,
          'canStartCalls': false,
          'isBotConversation': true,
          'isOfficial': true,
        },
      });
      expect(conv.permissions.canSendMessages, isTrue);
      expect(conv.permissions.canSendFiles, isTrue);
      expect(conv.permissions.canSendVoice, isFalse);
      expect(conv.permissions.canStartCalls, isFalse);
      expect(conv.permissions.isBotConversation, isTrue);
      expect(conv.permissions.isOfficial, isTrue);
    });
  });

  group('BotResponse capability flags', () {
    test('defaults allowCalls=false, allowVoice=false, allowFiles=true, allowGroupInvite=true',
        () {
      final bot = BotResponse.fromJson({
        'id': 'b1',
        'botUserId': 'u_bot',
        'name': 'Resume Bot',
        'username': 'resume_bot',
        'ownerId': 'u1',
      });
      expect(bot.allowCalls, isFalse);
      expect(bot.allowVoice, isFalse);
      expect(bot.allowFiles, isTrue);
      expect(bot.allowGroupInvite, isTrue);
    });

    test('parses explicit capability flags', () {
      final bot = BotResponse.fromJson({
        'id': 'b2',
        'botUserId': 'u_bot2',
        'name': 'Voice Bot',
        'username': 'voice_bot',
        'ownerId': 'u1',
        'allowCalls': true,
        'allowVoice': true,
        'allowFiles': false,
        'allowGroupInvite': false,
      });
      expect(bot.allowCalls, isTrue);
      expect(bot.allowVoice, isTrue);
      expect(bot.allowFiles, isFalse);
      expect(bot.allowGroupInvite, isFalse);
    });
  });

  group('callPermissionRejectionMessage', () {
    test('maps backend reasons to user-friendly messages', () {
      expect(
        callPermissionRejectionMessage('CHAT_REQUEST_NOT_ACCEPTED'),
        'You cannot call until the chat request is accepted.',
      );
      expect(
        callPermissionRejectionMessage('BOT_CALLS_NOT_ALLOWED'),
        'This bot does not support voice or video calls.',
      );
      expect(
        callPermissionRejectionMessage('CALL_PERMISSION_DENIED'),
        'You do not have permission to start a call in this conversation.',
      );
      expect(
        callPermissionRejectionMessage(null),
        'You do not have permission to start a call in this conversation.',
      );
    });
  });

  group('Official @in_love notifications', () {
    test('recognizes official system accounts', () {
      expect(isOfficialSystemAccount('in_love'), isTrue);
      expect(isOfficialSystemAccount('system_bot'), isTrue);
      expect(isOfficialSystemAccount('IN_LOVE'), isTrue);
      expect(isOfficialSystemAccount('resume_bot'), isFalse);
    });

    test('parses excludeDeviceSessionId in MessageMetadata', () {
      final meta = MessageMetadata.fromJson({
        'excludeDeviceSessionId': 'sess_123',
        'buttons': [
          [
            {
              'text': '🚫 Not me (Revoke session)',
              'callbackData': 'revoke_session:sess_123',
            }
          ]
        ],
      });
      expect(meta.excludeDeviceSessionId, 'sess_123');
      expect(meta.buttons?.first.first.callbackData, 'revoke_session:sess_123');
      expect(meta.toJson()['excludeDeviceSessionId'], 'sess_123');
    });

    test('resolves read-only banner for @in_love conversation', () {
      final conv = ConversationResponse(
        id: 'c_inlove',
        type: ConversationType.PRIVATE,
        members: [
          ConversationMemberResponse(
            userId: 'u_inlove',
            username: 'in_love',
            role: 'MEMBER',
            isBot: true,
          ),
          ConversationMemberResponse(
            userId: 'u1',
            username: 'alice',
            role: 'MEMBER',
          ),
        ],
        permissions: const ConversationPermissions(
          canSendMessages: false,
          canSendFiles: false,
          canSendVoice: false,
          canStartCalls: false,
          isBotConversation: true,
        ),
      );
      final perms =
          ConversationPermissionPolicy.resolve(conv, currentUserId: 'u1');
      expect(perms.canSendMessages, isFalse);
      expect(perms.canSendFiles, isFalse);
      expect(perms.canSendVoice, isFalse);
      expect(perms.canStartCalls, isFalse);
      expect(
        perms.disabledMessage,
        'Official In Love notifications — replies are disabled.',
      );
    });
  });

  group('Bot media metadata & UserResponse plan fields', () {
    test('parses fileUrl, caption, fileName, mimeType, fileSize in MessageMetadata',
        () {
      final meta = MessageMetadata.fromJson({
        'fileUrl': '/api/media/files/abc',
        'caption': 'Here is your generated resume!',
        'fileName': 'Resume.pdf',
        'mimeType': 'application/pdf',
        'fileSize': 142800,
      });
      expect(meta.fileUrl, '/api/media/files/abc');
      expect(meta.caption, 'Here is your generated resume!');
      expect(meta.fileName, 'Resume.pdf');
      expect(meta.mimeType, 'application/pdf');
      expect(meta.fileSize, 142800);
    });

    test('parses preferredLanguage, planTier, and planExpiresAt in UserResponse',
        () {
      final freeUser = UserResponse.fromJson({
        'id': 'u1',
        'username': 'alice',
        'email': 'a@b.com',
      });
      expect(freeUser.planTier, 'FREE');
      expect(freeUser.isPremium, isFalse);
      expect(freeUser.preferredLanguage, isNull);

      final proUser = UserResponse.fromJson({
        'id': 'u2',
        'username': 'bob',
        'email': 'b@b.com',
        'preferredLanguage': 'km',
        'planTier': 'PREMIUM',
        'planExpiresAt': '2027-01-01T00:00:00Z',
      });
      expect(proUser.preferredLanguage, 'km');
      expect(proUser.planTier, 'PREMIUM');
      expect(proUser.isPremium, isTrue);
      expect(proUser.planExpiresAt, '2027-01-01T00:00:00Z');
    });
  });
}
