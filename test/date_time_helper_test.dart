import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/util/DateTimeHelper.dart';

void main() {
  group('DateTimeHelper timezone conversion', () {
    const utcPlusSeven = Duration(hours: 7);
    const utcMinusFive = Duration(hours: -5);

    test('formats UTC timestamps in UTC+7, including a date rollover', () {
      final timestamp = DateTime.utc(2026, 12, 5, 17, 7);

      expect(
        DateTimeHelper.formatTime(timestamp, deviceOffset: utcPlusSeven),
        '00:07',
      );
      expect(
        DateTimeHelper.formatDate(timestamp, deviceOffset: utcPlusSeven),
        '06/12/2026',
      );
    });

    test('formats UTC timestamps in UTC-5', () {
      final timestamp = DateTime.utc(2026, 12, 5, 17, 7);

      expect(
        DateTimeHelper.formatTime(timestamp, deviceOffset: utcMinusFive),
        '12:07',
      );
      expect(
        DateTimeHelper.formatDate(timestamp, deviceOffset: utcMinusFive),
        '05/12/2026',
      );
    });

    test('treats offset-less backend timestamps as UTC', () {
      final timestamp = DateTimeHelper.parseTimestamp('2026-12-05T17:07:00');

      expect(timestamp?.toUtc(), DateTime.utc(2026, 12, 5, 17, 7));
      expect(
        DateTimeHelper.formatTime(timestamp, deviceOffset: utcPlusSeven),
        '00:07',
      );
    });

    test('honors an explicit backend offset before applying device offset', () {
      final timestamp = DateTimeHelper.parseTimestamp(
        '2026-12-05T17:07:00+02:00',
      );

      expect(timestamp?.toUtc(), DateTime.utc(2026, 12, 5, 15, 7));
      expect(
        DateTimeHelper.formatTime(timestamp, deviceOffset: utcMinusFive),
        '10:07',
      );
    });

    test('accepts legacy epoch-millisecond timestamps', () {
      final expected = DateTime.utc(2026, 12, 5, 17, 7);

      expect(
        DateTimeHelper.parseTimestamp(expected.millisecondsSinceEpoch)?.toUtc(),
        expected,
      );
    });

    test('serializes client-generated timestamps as UTC ISO-8601', () {
      final local = DateTime.parse('2026-12-06T00:07:00+07:00');

      expect(DateTimeHelper.toUtcIso8601(local), '2026-12-05T17:07:00.000Z');
      expect(DateTimeHelper.formatUtcOffset(utcPlusSeven), '+07:00');
      expect(DateTimeHelper.formatUtcOffset(utcMinusFive), '-05:00');
    });
  });
}
