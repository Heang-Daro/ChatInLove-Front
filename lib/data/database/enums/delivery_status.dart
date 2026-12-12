/// Lifecycle of a message inside the local database.
///
/// The value is persisted as text, so the enum can be extended without a
/// schema migration.
enum DeliveryStatus {
  /// Written locally, not yet acknowledged by the server.
  pending,

  /// The server accepted the message and returned its id.
  sent,

  /// The server confirmed that the message reached the other device.
  delivered,

  /// The other device has read the message.
  read,

  /// The send failed (offline, timeout, server error) and can be retried.
  failed,
}
