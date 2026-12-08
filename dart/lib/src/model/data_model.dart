import 'dart:convert';

import '../data/numeric.dart';
import '../registry/datatype_registry.dart';
import 'metadata.dart';

/// A query result containing one or more tables of rows.
final class DataModel {
  /// Creates a result from data that has already been decoded.
  DataModel({
    required List<List<Map<dynamic, dynamic>>> data,
    List<List<Metadata>>? meta,
    this.resultMessage = 'successfull',
    this.pagination,
  }) : data = List.unmodifiable(
         data.map(
           (table) => List<Map<dynamic, dynamic>>.unmodifiable(
             table.map(Map<dynamic, dynamic>.unmodifiable),
           ),
         ),
       ),
       meta = List.unmodifiable(
         meta?.map(List<Metadata>.unmodifiable) ??
             List.filled(data.length, const <Metadata>[]),
       ) {
    if (data.isEmpty) {
      throw const FormatException('A query result requires its main table.');
    }
    if (this.meta.length != this.data.length) {
      throw const FormatException('Data and metadata table counts differ.');
    }
  }

  /// The tables in query order, each containing its rows.
  final List<List<Map<dynamic, dynamic>>> data;

  /// The ordered descriptors for each table.
  final List<List<Metadata>> meta;

  /// Operation result message: "successfull" for success, "error-<message>" for errors
  final String resultMessage;

  /// Optional pagination metadata for the main group (data[0])
  final Pagination? pagination;

  /// Returns true if the operation was successful
  bool get isSuccess => resultMessage == 'successfull';

  /// Returns true if the operation failed
  bool get isError => resultMessage.startsWith('error-');

  /// Returns the error message (without "error-" prefix) if this is an error response
  String? get errorMessage => isError ? resultMessage.substring(6) : null;

  /// Returns the main group (data[0])
  List<Map<dynamic, dynamic>> get mainGroup => data.isNotEmpty ? data[0] : [];

  /// Returns the main ModelX descriptor (meta[0][0])
  Metadata? get mainModelDescriptor =>
      meta.isNotEmpty && meta[0].isNotEmpty ? meta[0][0] : null;

  /// Returns the main ModelX ID
  int? get mainModelId => mainModelDescriptor?.i;

  /// Returns the number of tables in this result
  int get tableCount => data.length;

  /// Returns the value for [fieldId] at the given table and row indexes.
  dynamic fieldById(int tableIndex, int rowIndex, int fieldId) {
    for (final field in meta[tableIndex].skip(1)) {
      if (field.i == fieldId) return data[tableIndex][rowIndex][field.c];
    }
    return null;
  }

  /// Decodes a ModelX query from the descriptors embedded in its response.
  ///
  /// Each metadata table starts with its ModelX descriptor, followed by the
  /// projected FieldX descriptors. Empty data tables retain the same metadata.
  static DataModel decodeResponse({required String body}) {
    final (data, metadata, resultMessage, pagination) = _responseTables(body);
    final tables = <List<Map<String, dynamic>>>[];
    final metadataTables = <List<Metadata>>[];

    for (var index = 0; index < data.length; index++) {
      final metadataTable = metadata[index];
      if (metadataTable is! List) {
        throw FormatException('Table $index requires a list of descriptors.');
      }
      if (metadataTable.isEmpty) {
        tables.add(_decodeRows(data[index], const {}));
        metadataTables.add(const []);
        continue;
      }
      final descriptors = metadataTable.map(_decodeDescriptor).toList();
      final model = descriptors.first;
      if (!model.isModelX) {
        throw FormatException(
          'Table $index must begin with a ModelX descriptor.',
        );
      }

      final fieldTypes = <String, int>{};
      final fieldIds = <int>{};
      for (final field in descriptors.skip(1)) {
        final dataType = field.dt!;
        if (!field.isFieldX || field.p != model.i) {
          throw FormatException(
            'Field ${field.i} does not belong to model ${model.i}.',
          );
        }
        if (!DataTypeRegistry.isValid(dataType)) {
          throw FormatException('Invalid DataTypeX ID for field ${field.i}.');
        }
        if (!fieldIds.add(field.i) || fieldTypes.containsKey(field.c)) {
          throw FormatException('Duplicate field in table $index.');
        }
        fieldTypes[field.c] = dataType;
      }

      tables.add(
        _decodeRows(data[index], fieldTypes, requireDescriptors: true),
      );
      metadataTables.add(descriptors);
    }
    return DataModel(
      data: tables,
      meta: metadataTables,
      resultMessage: resultMessage,
      pagination: pagination,
    );
  }

  static (List<dynamic>, List<dynamic>, String, Pagination?) _responseTables(
      String body) {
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
        data.length != metadata.length) {
      throw const FormatException('Invalid data or group metadata');
    }

    // Parse pagination if present
    Pagination? pagination;
    if (decoded.containsKey('pagination')) {
      final paginationJson = decoded['pagination'];
      if (paginationJson is Map<String, dynamic>) {
        pagination = Pagination._fromJson(paginationJson);
      }
    }

    return (data, metadata, message, pagination);
  }

  static Metadata _decodeDescriptor(dynamic value) {
    if (value is! Map<String, dynamic> ||
        value.length != 6 ||
        value['c'] is! String ||
        value['n'] is! String) {
      throw const FormatException('Invalid metadata descriptor');
    }
    final id = _descriptorInt(value['i'], 'i');
    final code = value['c'] as String;
    if (id <= 0 || code.isEmpty) {
      throw const FormatException(
        'A descriptor requires a positive ID and a code.',
      );
    }
    try {
      return Metadata(
        i: id,
        c: code,
        n: value['n'] as String,
        t: _descriptorInt(value['t'], 't'),
        p: _descriptorInt(value['p'], 'p'),
        dt: _descriptorInt(value['dt'], 'dt'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid metadata descriptor: ${error.message}');
    }
  }

  static int _descriptorInt(dynamic value, String key) {
    if (value is _JsonNumber) {
      final integer = int.tryParse(value.source);
      if (integer != null &&
          BigInt.tryParse(value.source) == BigInt.from(integer)) {
        return integer;
      }
    }
    throw FormatException(
      'Metadata $key must be an exactly representable integer.',
    );
  }

  static List<Map<String, dynamic>> _decodeRows(
    dynamic group,
    Map<String, int> fieldTypes, {
    bool requireDescriptors = false,
  }) {
    if (group is! List) {
      throw const FormatException('Group must be an array');
    }
    final rows = <Map<String, dynamic>>[];
    for (final row in group) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Row must be an object');
      }
      final converted = <String, dynamic>{};
      for (final entry in row.entries) {
        final type = fieldTypes[entry.key];
        if (type == null && requireDescriptors) {
          throw FormatException('Missing descriptor for field ${entry.key}.');
        }
        converted[entry.key] = type == null
            ? _ordinaryValue(entry.value)
            : _convertValue(entry.value, type);
      }
      rows.add(converted);
    }
    return rows;
  }

  // Converts an exact JSON number according to its declared field type.
  static dynamic _convertValue(dynamic value, int dataType) {
    if (value == null) return null;
    if (value is List) {
      return value.map((item) => _convertValue(item, dataType)).toList();
    }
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

/// Pagination metadata for the main group
final class Pagination {
  const Pagination({
    required this.limit,
    required this.offset,
    this.total,
    this.hasMore,
  });

  factory Pagination._fromJson(Map<String, dynamic> json) {
    return Pagination(
      limit: json['limit'] as int,
      offset: json['offset'] as int,
      total: json['total'] as int?,
      hasMore: json['has_more'] as bool?,
    );
  }

  final int limit;
  final int offset;
  final int? total;
  final bool? hasMore;

  @override
  String toString() =>
      'Pagination(limit: $limit, offset: $offset, total: $total, hasMore: $hasMore)';
}
