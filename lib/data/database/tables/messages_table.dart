import 'package:drift/drift.dart';

import '../../../model/emun/MessageType.dart';
import '../enums/delivery_status.dart';

/// A message as it is stored on the device.
///
/// A message exists in the database *before* it is sent to the server
/// (optimistic UI) and is reconciled once the server answers.
@TableIndex(name: 'messages_chat_ts_idx', columns: {#chatId, #timestamp})
@TableIndex(name: 'messages_server_id_idx', columns: {#serverId})
class Messages extends Table {
  /// Client side uuid v4. It is the primary key and never changes.
  TextColumn get localId => text()();

  /// Id assigned by the server. Null while the message is still pending.
  TextColumn get serverId => text().nullable()();

  /// Chat this message belongs to.
  TextColumn get chatId => text()();

  /// Author of the message.
  TextColumn get senderId => text()();

  /// Message body. For media messages this holds the path/URL of the file.
  TextColumn get content => text()();

  /// Path of a file that was downloaded to the device (optional).
  TextColumn get mediaLocalPath => text().nullable()();

  /// Absolute url of a media message.
  TextColumn get mediaUrl => text().nullable()();

  /// Creation time. For pending messages this is the local time.
  DateTimeColumn get timestamp => dateTime()();

  /// Delivery state of the message.
  TextColumn get status => textEnum<DeliveryStatus>()();

  /// Type of the message (text, image, voice, ...).
  TextColumn get messageType => textEnum<MessageType>()();

  /// Monotonic sequence id assigned by the server, used for delta sync.
  IntColumn get sequenceId => integer().nullable()();

  @override
  Set<Column> get primaryKey => {localId};
}
