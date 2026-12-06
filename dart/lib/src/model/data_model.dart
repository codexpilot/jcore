import 'dart:convert';

import '../data/numeric.dart';
import '../registry/datatype_registry.dart';
import 'meta.dart';

/// A query result containing one or more tables of rows.
final class DataModel {
  /// Creates a result from data that has already been decoded.
  DataModel({
    required List<List<Map<dynamic, dynamic>>> data,
    List<Map<int, MetaField>> schema = const [],
  }) : data = List.unmodifiable(
         data.map(
           (table) => List<Map<dynamic, dynamic>>.unmodifiable(
             table.map(Map<dynamic, dynamic>.unmodifiable),
           ),
         ),
       ),
       schema = List.unmodifiable(
         List.generate(
           data.length,
           (index) => index < schema.length
               ? Map<int, MetaField>.unmodifiable(schema[index])
               : const <int, MetaField>{},
         ),
       ) {
    if (data.isEmpty) {
      throw const FormatException('A query result requires its main table.');
    }
  }

  /// The tables in query order, each containing its rows.
  final List<List<Map<dynamic, dynamic>>> data;

  /// The projected fields for each table, keyed by FieldX ID.
  final List<Map<int, MetaField>> schema;

  /// Returns the value for [fieldId] at the given table and row indexes.
  dynamic fieldById(int tableIndex, int rowIndex, int fieldId) {
    final field = schema[tableIndex][fieldId];
    return field == null ? null : data[tableIndex][rowIndex][field.c];
  }

  /// Decodes a query result using the field schemas from [meta].
  ///
  /// Each wire group becomes a table at the same index, even when it is empty.
  static DataModel decodeResponse({required String body, required Meta meta}) {
    final decoded = _decodeExactJson(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Response must be an object');
    }
    if (decoded.containsKey('parents')) {
      throw const FormatException(
        'The parents response field is not supported',
      );
    }
    final result = decoded['result'];
    if (result is! Map || result['message'] is! String) {
      throw const FormatException('Missing result message');
    }
    final message = result['message'] as String;
    if (message.startsWith('error-') && message.length > 6) {
      throw FormatException(message);
    }
    if (message != 'successfull') {
      throw const FormatException('Invalid result message');
    }

    final data = decoded['data'];
    final metadata = decoded['meta'];
    if (data is! List ||
        metadata is! List ||
        data.isEmpty ||
        data.length != metadata.length ||
        metadata.any((entry) => entry is! Map<String, dynamic>)) {
      throw const FormatException('Invalid data or group metadata');
    }

    final tables = <List<Map<dynamic, dynamic>>>[];
    for (var index = 0; index < data.length; index++) {
      final group = data[index];
      if (group is! List) {
        throw const FormatException('Group must be an array');
      }
      final schema = index < meta.schema.length
          ? meta.schema[index]
          : const <int, MetaField>{};
      final fields = {for (final field in schema.values) field.c: field};
      final rows = <Map<String, dynamic>>[];
      for (final row in group) {
        if (row is! Map<String, dynamic>) {
          throw const FormatException('Row must be an object');
        }
        rows.add(_convertRowTypes(row, fields));
      }
      tables.add(rows);
    }
    return DataModel(data: tables, schema: meta.schema);
  }

  // Converts row values from JSON representation to Dart types based on schema.
  static Map<String, dynamic> _convertRowTypes(
    Map<String, dynamic> row,
    Map<String, MetaField> fields,
  ) {
    final converted = <String, dynamic>{};
    for (final entry in row.entries) {
      final key = entry.key;
      final value = entry.value;

      final field = fields[key];

      if (field == null) {
        converted[key] = _ordinaryValue(value);
        continue;
      }

      // Convert based on data type
      converted[key] = _convertValue(value, field.dt);
    }
    return converted;
  }

  // Converts an exact JSON number according to its declared field type.
  static dynamic _convertValue(dynamic value, int dataType) {
    if (value == null) return null;
    if (dataType == 3) {
      if (value is! _JsonNumber) {
        throw FormatException('INT64 must be a JSON number');
      }
      final numeric = Numeric.parse(value.source);
      if (!numeric.isInteger) throw FormatException('INT64 must be an integer');
      final integer = numeric.toBigInt();
      final limit = BigInt.one << 63;
      if (integer < -limit || integer >= limit) {
        throw FormatException('INT64 is outside its supported range');
      }
      return integer;
    }
    if (DataTypeRegistry.isValidNumeric(dataType)) {
      if (value is! _JsonNumber) {
        throw FormatException('NUMERIC must be a JSON number');
      }
      return Numeric.parse(value.source);
    }
    return _ordinaryValue(value);
  }
}

final class _JsonNumber {
  const _JsonNumber(this.source);
  final String source;
}

// Preserve number lexemes before dart:convert can round them on Flutter Web.
// Scan decoded property names as well as raw text so escaped user keys cannot
// collide with the marker. dart:convert validates the original JSON syntax.
dynamic _decodeExactJson(String input) {
  final original = jsonDecode(input);
  bool hasKey(dynamic value, String marker) {
    if (value is Map<String, dynamic>) {
      return value.containsKey(marker) ||
          value.values.any((v) => hasKey(v, marker));
    }
    return value is List && value.any((v) => hasKey(v, marker));
  }

  var marker = '__jcore_json_number__';
  while (hasKey(original, marker)) {
    marker += '_';
  }
  final numberPattern = RegExp(
    r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?',
  );
  final out = StringBuffer();
  var inString = false;
  var escaped = false;
  for (var i = 0; i < input.length;) {
    final c = input[i];
    if (inString) {
      out.write(c);
      if (escaped) {
        escaped = false;
      } else if (c == r'\') {
        escaped = true;
      } else if (c == '"') {
        inString = false;
      }
      i++;
      continue;
    }
    if (c == '"') {
      inString = true;
      out.write(c);
      i++;
      continue;
    }
    if (c == '-' || (c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57)) {
      final match = numberPattern.matchAsPrefix(input, i);
      if (match == null) throw FormatException('Invalid JSON number');
      out.write('{"$marker":${jsonEncode(match.group(0))}}');
      i = match.end;
      continue;
    }
    out.write(c);
    i++;
  }
  dynamic restore(dynamic value) {
    if (value is Map<String, dynamic>) {
      if (value.length == 1 && value[marker] is String) {
        return _JsonNumber(value[marker] as String);
      }
      return value.map((key, item) => MapEntry(key, restore(item)));
    }
    if (value is List) return value.map(restore).toList();
    return value;
  }

  return restore(jsonDecode(out.toString()));
}

dynamic _ordinaryValue(dynamic value) {
  if (value is _JsonNumber) return num.parse(value.source);
  if (value is List) return value.map(_ordinaryValue).toList();
  if (value is Map<String, dynamic>) {
    return value.map((key, item) => MapEntry(key, _ordinaryValue(item)));
  }
  return value;
}
