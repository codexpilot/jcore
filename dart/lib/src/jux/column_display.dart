import '../registry/datatype_registry.dart';

String formatColumnValue(Object value, int dataTypeId) {
  switch (dataTypeId) {
    case 0: // BOOLEAN
      if (value is bool) return value ? 'Yes' : 'No';
    case 4: // DATETIME
      if (value is int) {
        final date = DateTime.fromMillisecondsSinceEpoch(value);
        return '${date.year}-${_twoDigits(date.month)}-${_twoDigits(date.day)} '
            '${_twoDigits(date.hour)}:${_twoDigits(date.minute)}';
      }
    case 5: // TIME
      if (value is int && value >= 0 && value < Duration.millisecondsPerDay) {
        final time = Duration(milliseconds: value);
        final hours = _twoDigits(time.inHours);
        final minutes = _twoDigits(time.inMinutes % 60);
        final seconds = _twoDigits(time.inSeconds % 60);
        final milliseconds = (value % 1000).toString().padLeft(3, '0');
        return '$hours:$minutes:$seconds.$milliseconds';
      }
  }
  return value.toString();
}

String columnDataTypeName(int dataTypeId) {
  if (DataTypeRegistry.isValidText(dataTypeId)) return 'text';
  if (DataTypeRegistry.isValidNumeric(dataTypeId)) return 'numeric';
  return DataTypeRegistry.nameOf(dataTypeId)?.toLowerCase() ?? 'unknown';
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');
