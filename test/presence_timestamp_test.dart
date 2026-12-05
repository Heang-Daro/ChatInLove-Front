import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/service/PresenceService.dart';

void main() {
  group('UserPresence timestamp parsing', () {
    test('parses ISO UTC last-seen values', () {
      final presence = UserPresence.fromJson({
        'userId': 'user-1',
        'online': false,
        'lastSeen': '2026-12-05T17:07:00Z',
      });

      expect(presence.lastSeen?.toUtc(), DateTime.utc(2026, 12, 5, 17, 7));
    });

    test('keeps accepting legacy epoch-millisecond values', () {
      final instant = DateTime.utc(2026, 12, 5, 17, 7);
      final presence = UserPresence.fromJson({
        'userId': 'user-1',
        'online': false,
        'lastSeen': instant.millisecondsSinceEpoch,
      });

      expect(presence.lastSeen?.toUtc(), instant);
    });

    test('online users have no last-seen timestamp', () {
      final presence = UserPresence.fromJson({
        'userId': 'user-1',
        'online': true,
      });

      expect(presence.lastSeen, isNull);
    });
  });
}
