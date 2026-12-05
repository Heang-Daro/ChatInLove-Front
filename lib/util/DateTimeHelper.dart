import 'package:intl/intl.dart';

class DateTimeHelper {
  static final RegExp _timezoneSuffix = RegExp(r'(?:[zZ]|[+-]\d{2}:\d{2})$');

  static Duration get deviceUtcOffset => DateTime.now().timeZoneOffset;

  static String get deviceUtcOffsetString => formatUtcOffset(deviceUtcOffset);

  static DateTime? parseTimestamp(dynamic value) {
    DateTime? utcTimestamp;

    if (value is String) {
      final timestamp = value.trim();
      if (timestamp.isEmpty) return null;
      final normalized = _timezoneSuffix.hasMatch(timestamp)
          ? timestamp
          : '${timestamp}Z';
      utcTimestamp = DateTime.tryParse(normalized)?.toUtc();
    } else if (value is num) {
      if (value <= 0) return null;
      utcTimestamp = DateTime.fromMillisecondsSinceEpoch(
        value.toInt(),
        isUtc: true,
      );
    } else if (value is List && value.length >= 3) {
      try {
        final parts = value.map((part) => (part as num).toInt()).toList();
        while (parts.length < 6) {
          parts.add(0);
        }
        utcTimestamp = DateTime.utc(
          parts[0],
          parts[1],
          parts[2],
          parts[3],
          parts[4],
          parts.length > 5 ? parts[5] : 0,
          parts.length > 6 ? parts[6] : 0,
          parts.length > 7 ? parts[7] : 0,
        );
      } on TypeError {
        return null;
      } on RangeError {
        return null;
      }
    }

    if (utcTimestamp == null) return null;
    return utcTimestamp.toLocal();
  }

  static DateTime localize(DateTime timestamp, {Duration? deviceOffset}) {
    final utcTimestamp = timestamp.toUtc();
    return deviceOffset == null
        ? utcTimestamp.toLocal()
        : utcTimestamp.add(deviceOffset);
  }

  static String toUtcIso8601(DateTime timestamp) =>
      timestamp.toUtc().toIso8601String();

  static String formatUtcOffset(Duration offset) {
    final sign = offset.isNegative ? '-' : '+';
    final minutes = offset.inMinutes.abs();
    final hoursPart = (minutes ~/ 60).toString().padLeft(2, '0');
    final minutesPart = (minutes % 60).toString().padLeft(2, '0');
    return '$sign$hoursPart:$minutesPart';
  }

  static String formatTime(DateTime? timestamp, {Duration? deviceOffset}) {
    if (timestamp == null) return '';
    return DateFormat(
      'HH:mm',
    ).format(localize(timestamp, deviceOffset: deviceOffset));
  }

  static String formatDate(
    DateTime? timestamp, {
    Duration? deviceOffset,
    String pattern = 'dd/MM/yyyy',
  }) {
    if (timestamp == null) return '';
    return DateFormat(
      pattern,
    ).format(localize(timestamp, deviceOffset: deviceOffset));
  }

  static String formatConversationPreview(
    DateTime? timestamp, {
    Duration? deviceOffset,
  }) {
    if (timestamp == null) return '';

    final local = localize(timestamp, deviceOffset: deviceOffset);
    final now = deviceOffset == null
        ? DateTime.now()
        : DateTime.now().toUtc().add(deviceOffset);
    final today = DateTime.utc(now.year, now.month, now.day);
    final messageDay = DateTime.utc(local.year, local.month, local.day);
    final dayDifference = today.difference(messageDay).inDays;

    if (dayDifference == 0) {
      return formatTime(timestamp, deviceOffset: deviceOffset);
    }
    if (dayDifference < 7) {
      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return days[local.weekday - 1];
    }
    return formatDate(timestamp, deviceOffset: deviceOffset, pattern: 'd/M');
  }

  static String formatTimeAgo(
    DateTime? timestamp, {
    Duration? deviceOffset,
    String prefix = '',
    String unknown = 'Unknown',
    String datePattern = 'dd/MM/yyyy',
    bool verboseUnits = false,
    bool capitalize = false,
  }) {
    if (timestamp == null) return unknown;

    final difference = DateTime.now().toUtc().difference(timestamp.toUtc());
    if (difference.inMinutes < 1) {
      return '$prefix${capitalize ? 'Just now' : 'just now'}';
    }
    if (difference.inMinutes < 60) {
      return '$prefix${difference.inMinutes}${verboseUnits ? ' min' : 'm'} ago';
    }
    if (difference.inHours < 24) {
      return '$prefix${difference.inHours} h ago';
    }
    if (difference.inDays < 7) {
      return '$prefix${difference.inDays} d ago';
    }

    final local = localize(timestamp, deviceOffset: deviceOffset);
    return '$prefix${DateFormat(datePattern).format(local)}';
  }
}
