class DisplayDateTimeFormatter {
  const DisplayDateTimeFormatter._();

  static String format(Object? value) {
    final dateTime = _parse(value);
    if (dateTime == null) return '-';
    final local = dateTime.toLocal();
    return '${_formatDate(local)} ${_formatTime(local)}';
  }

  static String formatDate(Object? value) {
    final dateTime = _parse(value);
    if (dateTime == null) return '-';
    return _formatDate(dateTime.toLocal());
  }

  static String formatTime(Object? value) {
    final dateTime = _parse(value);
    if (dateTime == null) return '-';
    return _formatTime(dateTime.toLocal());
  }

  static String _formatDate(DateTime value) =>
      '${_two(value.day)}/${_two(value.month)}/${value.year.toString().padLeft(4, '0')}';

  static String _formatTime(DateTime value) =>
      '${_two(value.hour)}:${_two(value.minute)}';

  static String _two(int value) => value.toString().padLeft(2, '0');

  static DateTime? _parse(Object? value) {
    if (value is DateTime) return value;
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) return null;
    return DateTime.tryParse(text);
  }
}
