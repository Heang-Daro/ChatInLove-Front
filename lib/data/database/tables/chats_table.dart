import 'package:drift/drift.dart';

/// A chat (conversation) as it is stored on the device.
@TableIndex(name: 'chats_updated_at_idx', columns: {#updatedAt})
class Chats extends Table {
  /// Server id of the conversation.
  TextColumn get id => text()();

  /// Display name of the chat (group name or the partner's username).
  TextColumn get name => text().withDefault(const Constant(''))();

  /// Preview of the last message, used by the chat list.
  TextColumn get lastMessage => text().nullable()();

  /// Number of messages that arrived while the chat was not open.
  IntColumn get unreadCount => integer().withDefault(const Constant(0))();

  /// Timestamp of the last activity, used to sort the chat list.
  DateTimeColumn get updatedAt =>
      dateTime().withDefault(currentDateAndTime)();

  /// Highest server sequence id that was synced for this chat. Used to ask
  /// the backend for everything that was missed while offline.
  IntColumn get lastSequenceId => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}
