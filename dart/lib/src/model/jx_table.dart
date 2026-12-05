import 'dart:collection';
import 'dart:convert';

import '../registry/datatype_registry.dart';
import 'meta.dart';
import '../data/numeric.dart';

/// An immutable grouped query result decoded from the JCore response contract.
/// Relationship fields remain in their returned rows; no parent offsets are
/// inferred. Drafts receive their own mutable copies of values.
final class JxTable {
  /// Creates a grouped table from decoded JSON and metadata.
  JxTable({required this.meta, required this._data}) {
    if (_data.isEmpty) {
      throw FormatException('A successful result must contain a main group');
    }
  }

  /// Decodes and validates a successful grouped response.
  factory JxTable.fromJson({required String body, required Meta meta}) {
    final decoded = _decodeExactJson(body);
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('Response must be an object');
    }
    final message = decoded['result'];
    if (message is! Map || message['message'] is! String) {
      throw FormatException('Missing result message');
    }
    final result = message['message'] as String;
    if (result.startsWith('error-') && result.length > 6) {
      throw FormatException(result);
    }
    if (result != 'successfull') {
      throw FormatException('Invalid result message');
    }
    final dataJson = decoded['data'];
    final groupMeta = decoded['meta'];
    if (dataJson is! List ||
        groupMeta is! List ||
        dataJson.isEmpty ||
        dataJson.length != groupMeta.length ||
        groupMeta.any((element) => element is! Map)) {
      throw FormatException('Invalid data or group metadata');
    }

    final data = <List<Map<String, dynamic>>>[];
    for (var groupIndex = 0; groupIndex < dataJson.length; groupIndex++) {
      final group = dataJson[groupIndex];
      if (group is! List) throw FormatException('Group must be an array');
      final schema = groupIndex < meta.schema.length
          ? meta.schema[groupIndex]
          : null;
      final rows = <Map<String, dynamic>>[];
      for (final row in group) {
        if (row is! Map<String, dynamic>) {
          throw FormatException('Row must be an object');
        }
        rows.add(
          Map<String, dynamic>.unmodifiable(_convertRowTypes(row, schema)),
        );
      }
      data.add(List.unmodifiable(rows));
    }
    return JxTable(meta: meta, data: List.unmodifiable(data));
  }

  /// The model metadata including schema for each group.
  final Meta meta;

  final List<List<Map<String, dynamic>>> _data;

  /// The number of groups in this result.
  int get groupCount => _data.length;

  /// The number of rows in a specific group.
  int rowCount(int groupIndex) {
    _checkGroupIndex(groupIndex);
    return _data[groupIndex].length;
  }

  /// Read-only access to all groups.
  UnmodifiableListView<List<Map<String, dynamic>>> get groups =>
      UnmodifiableListView(_data);

  /// Get all rows in a specific group.
  List<Map<String, dynamic>> groupRows(int groupIndex) {
    _checkGroupIndex(groupIndex);
    return _data[groupIndex];
  }

  /// Get a specific row by group and row index.
  Map<String, dynamic> rowAt(int groupIndex, int rowIndex) {
    _checkGroupIndex(groupIndex);
    final group = _data[groupIndex];
    if (rowIndex < 0 || rowIndex >= group.length) {
      throw RangeError.index(rowIndex, group, 'rowIndex');
    }
    return group[rowIndex];
  }

  /// Read a field value from a row by field code.
  ///
  /// Returns null for unknown field codes or null values.
  dynamic fieldByCode(int groupIndex, int rowIndex, String code) {
    final row = rowAt(groupIndex, rowIndex);
    return row[code];
  }

  /// Read a field value from a row by FieldX ID.
  ///
  /// Returns null for unknown field IDs or null values.
  dynamic fieldById(int groupIndex, int rowIndex, int fieldId) {
    _checkGroupIndex(groupIndex);
    final schema = meta.schema[groupIndex];
    final field = schema[fieldId];
    if (field == null) return null;
    return fieldByCode(groupIndex, rowIndex, field.c);
  }

  /// Create a mutable copy of a row for editing.
  ///
  /// The draft is independent of the cached table. Field edits affect
  /// only the returned map.
  Map<String, dynamic> draftRow(int groupIndex, int rowIndex) {
    final row = rowAt(groupIndex, rowIndex);
    return Map<String, dynamic>.of(row);
  }

  void _checkGroupIndex(int groupIndex) {
    if (groupIndex < 0 || groupIndex >= _data.length) {
      throw RangeError.index(groupIndex, _data, 'groupIndex');
    }
  }

  /// Converts row values from JSON representation to Dart types based on schema.
  static Map<String, dynamic> _convertRowTypes(
    Map<String, dynamic> row,
    Map<int, MetaField>? schema,
  ) {
    if (schema == null) return _ordinaryValue(row) as Map<String, dynamic>;

    final converted = <String, dynamic>{};
    for (final entry in row.entries) {
      final key = entry.key;
      final value = entry.value;

      // Find field by code
      final field = schema.values.cast<MetaField?>().firstWhere(
        (f) => f?.c == key,
        orElse: () => null,
      );

      if (field == null) {
        converted[key] = _ordinaryValue(value);
        continue;
      }

      // Convert based on data type
      converted[key] = _convertValue(value, field.dt);
    }
    return converted;
  }

  /// Converts an exact JSON number according to its declared field type.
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
