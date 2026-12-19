import 'package:flutter_test/flutter_test.dart';
import 'package:virtual_currency_cards/utils/date_time_formatter.dart';

void main() {
  test(
    'formats ISO timestamps without exposing ISO separators or zone suffix',
    () {
      final formatted = DisplayDateTimeFormatter.format('2026-06-05T14:07:09Z');

      expect(formatted, matches(RegExp(r'^\d{2}/\d{2}/2026 \d{2}:\d{2}$')));
      expect(formatted, isNot(contains('T')));
      expect(formatted, isNot(contains('Z')));
    },
  );

  test('formats date and time independently and handles invalid values', () {
    final value = DateTime(2026, 6, 5, 14, 7);

    expect(DisplayDateTimeFormatter.formatDate(value), '05/06/2026');
    expect(DisplayDateTimeFormatter.formatTime(value), '14:07');
    expect(DisplayDateTimeFormatter.format('not-a-date'), '-');
    expect(DisplayDateTimeFormatter.format(null), '-');
  });
}
