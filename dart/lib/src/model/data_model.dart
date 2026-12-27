import 'dart:convert';
import 'dart:typed_data';

import '../data/numeric.dart';
import '../processing/backend.dart' as engine;
import '../registry/datatype_registry.dart';
import 'metadata.dart';

// The gateway passes UTF-8 directly to avoid a UTF-16 round trip on native.
DataModel decodeQueryBytes(List<int> bytes) =>
    DataModel._decodeSingle(bytes, attachPagination: true).model;
List<DataModel> decodeComposedBytes(List<int> bytes) =>
    DataModel._decodeComposed(bytes, attachPagination: true).models;

// Shared by the web implementation and bounded native fallbacks.
ComposedQueryResult decodePortableQuery(Object body, bool attachPagination) {
  final (data, metadata, pagination) = DataModel._responseTables(body);
  return (
    models: List.unmodifiable([
      for (var index = 0; index < data.length; index++)
        DataModel._decodeTable(
          data[index],
          metadata[index],
          index: index,
          allowDescriptorless: data.length == 1,
          pagination: index == 0 && attachPagination ? pagination : null,
        ),
    ]),
    pagination: pagination,
  );
}

/// A table and the page information for the request that produced it.
typedef PagedQueryResult = ({DataModel model, Pagination? pagination});

/// Ordered result groups and the page information for the main group.
typedef ComposedQueryResult = ({
  List<DataModel> models,
  Pagination? pagination,
});

/// A query result representing exactly one table with positional rows.
final class DataModel {
  /// Creates a result from data that has already been decoded.
  DataModel({
    required List<List<dynamic>> data,
    List<Metadata>? meta,
    this.resultMessage = 'successfull',
    this.pagination,
  }) : data = List.unmodifiable(
         data.map((row) => List<dynamic>.unmodifiable(row.map(_freezeValue))),
       ),
       meta = List.unmodifiable(meta ?? const <Metadata>[]),
       _codeToIndex = meta != null && meta.isNotEmpty
           ? {for (var i = 1; i < meta.length; i++) meta[i].c: i - 1}
           : const {},
       _idToIndex = meta != null && meta.isNotEmpty
           ? {for (var i = 1; i < meta.length; i++) meta[i].i: i - 1}
           : const {} {
    if (this.meta.isNotEmpty) {
      if (!this.meta[0].isModelX) {
        throw const FormatException('meta[0] must be a ModelX descriptor.');
      }
      for (var i = 1; i < this.meta.length; i++) {
        if (!this.meta[i].isFieldX) {
          throw FormatException('meta[$i] must be a FieldX descriptor.');
        }
      }
    }
  }

  static Object? _freezeValue(Object? value) => _snapshotValue(value);

  /// The rows in positional format (each row is `List<dynamic>`).
  final List<List<dynamic>> data;

  /// The ordered descriptors: meta[0] is ModelX, meta[1+] are FieldX columns.
  final List<Metadata> meta;

  /// Pre-computed field code to column index map for O(1) lookups.
  final Map<String, int> _codeToIndex;

  /// Pre-computed field ID to column index map for O(1) lookups.
  final Map<int, int> _idToIndex;

  /// Operation result message: "successfull" for success, `error-<message>` for errors
  final String resultMessage;

  /// Optional pagination metadata
  final Pagination? pagination;

  /// Returns true if the operation was successful
  bool get isSuccess => resultMessage == 'successfull';

  /// Returns true if the operation failed
  bool get isError => resultMessage.startsWith('error-');

  /// Returns the error message (without "error-" prefix) if this is an error response
  String? get errorMessage => isError ? resultMessage.substring(6) : null;

  /// Returns the ModelX descriptor (meta[0])
  Metadata? get modelDescriptor => meta.isNotEmpty ? meta[0] : null;

  /// Returns the ModelX ID
  int? get modelId => modelDescriptor?.i;

  /// Returns the value for [fieldCode] at the given row index.
  dynamic fieldByCode(String code, int rowIndex) {
    final columnIndex = columnIndexByCode(code);
    return columnIndex >= 0 && rowIndex < data.length
        ? data[rowIndex][columnIndex]
        : null;
  }

  /// Returns the value for [fieldId] at the given row index.
  dynamic fieldById(int fieldId, int rowIndex) {
    final columnIndex = columnIndexById(fieldId);
    return columnIndex >= 0 && rowIndex < data.length
        ? data[rowIndex][columnIndex]
        : null;
  }

  /// Returns the column index for a field code, or -1 if not found.
  int columnIndexByCode(String code) => _codeToIndex[code] ?? -1;

  /// Returns the column index for a field ID, or -1 if not found.
  int columnIndexById(int fieldId) => _idToIndex[fieldId] ?? -1;

  /// Returns the value at the given position in a row.
  dynamic fieldAt(int rowIndex, int columnIndex) {
    return rowIndex < data.length && columnIndex < data[rowIndex].length
        ? data[rowIndex][columnIndex]
        : null;
  }

  /// Read-only keyed rows for consumers with runtime field definitions.
  ///
  /// The view is built on first access and shared by all readers of this model.
  late final List<Map<String, dynamic>> rowsByCode = List.unmodifiable([
    for (final row in data)
      Map<String, dynamic>.unmodifiable({
        for (
          var column = 0;
          column < row.length && column + 1 < meta.length;
          column++
        )
          meta[column + 1].c: row[column],
      }),
  ]);

  /// Resolves a typed column in this immutable projection.
  ///
  /// Bind each column once per result when building a typed row adapter.
  /// Use a nullable [T] when the field contract permits null values.
  T Function(int rowIndex) bindField<T>(
    String code, {
    required int modelId,
    required int dataTypeId,
  }) {
    if (this.modelId != modelId) {
      throw FormatException('Expected ModelX $modelId, got ${this.modelId}.');
    }
    final column = columnIndexByCode(code);
    if (column < 0) {
      throw FormatException('ModelX $modelId does not project "$code".');
    }
    final descriptor = meta[column + 1];
    if (descriptor.p != modelId || descriptor.dt != dataTypeId) {
      throw FormatException(
        'Field "$code" must belong to ModelX $modelId and use DataTypeX '
        '$dataTypeId; got owner ${descriptor.p} and type ${descriptor.dt}.',
      );
    }
    return (rowIndex) {
      final row = data[rowIndex];
      if (column >= row.length) {
        throw FormatException(
          'Row $rowIndex is missing projected field "$code".',
        );
      }
      final Object? value = row[column];
      if (value is T) return value;
      throw FormatException(
        'Field "$code" in row $rowIndex must be $T; got ${value.runtimeType}.',
      );
    };
  }

  /// Decodes a normal query response (single table).
  static DataModel decodeResponse({required String body}) =>
      _decodeSingle(body, attachPagination: true).model;

  /// Decodes a normal result with pagination kept alongside the table.
  static PagedQueryResult decodePagedResponse({required String body}) =>
      _decodeSingle(body, attachPagination: false);

  static PagedQueryResult _decodeSingle(
    Object body, {
    required bool attachPagination,
  }) {
    final result = engine.decode(body, attachPagination);
    if (result.models.length != 1) {
      throw const FormatException(
        'Normal query must have exactly one table. Use decodeComposedResponse for multi-group results.',
      );
    }
    return (model: result.models.single, pagination: result.pagination);
  }

  /// Decodes a composed query and returns one table per group in order.
  static List<DataModel> decodeComposedResponse({required String body}) =>
      _decodeComposed(body, attachPagination: true).models;

  /// Decodes all composed groups with main-group pagination on the result.
  static ComposedQueryResult decodeComposedResult({required String body}) =>
      _decodeComposed(body, attachPagination: false);

  static ComposedQueryResult _decodeComposed(
    Object body, {
    required bool attachPagination,
  }) {
    final result = engine.decode(body, attachPagination);
    if (result.models.length < 2) {
      throw const FormatException(
        'Composed query must have multiple tables. Use decodeResponse for single-table results.',
      );
    }
    return result;
  }

  static DataModel _decodeTable(
    Object? data,
    Object? metadata, {
    required int index,
    required bool allowDescriptorless,
    Pagination? pagination,
  }) {
    if (metadata is! List) {
      throw FormatException('Table $index requires a list of descriptors.');
    }
    if (metadata.isEmpty) {
      if (!allowDescriptorless) {
        throw FormatException('Table $index requires descriptors.');
      }
      return DataModel(data: _decodeSystemRows(data), pagination: pagination);
    }

    final descriptors = metadata.map(_decodeDescriptor).toList();
    final model = descriptors.first;
    if (!model.isModelX) {
      throw FormatException(
        'Table $index must begin with a ModelX descriptor.',
      );
    }

    final fieldTypes = <String, int>{};
    final fieldIds = <int>{};
    for (final field in descriptors.skip(1)) {
      if (!field.isFieldX || field.p != model.i) {
        throw FormatException(
          'Field ${field.i} does not belong to model ${model.i}.',
        );
      }
      final dataType = field.dt;
      if (dataType == null || !DataTypeRegistry.isValid(dataType)) {
        throw FormatException('Invalid DataTypeX ID for field ${field.i}.');
      }
      if (!fieldIds.add(field.i) || fieldTypes.containsKey(field.c)) {
        throw FormatException('Duplicate field in table $index.');
      }
      fieldTypes[field.c] = dataType;
    }

    return DataModel(
      data: _decodePositionalRows(data, descriptors, fieldTypes),
      meta: descriptors,
      pagination: pagination,
    );
  }

  static (List<dynamic>, List<dynamic>, Pagination?) _responseTables(
    Object body,
  ) {
    final decoded = _decodeExactJson(
      body is String ? body : utf8.decode(body as List<int>),
    );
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

    final paginationJson = decoded['pagination'];
    if (decoded.containsKey('pagination') &&
        paginationJson is! Map<String, dynamic>) {
      throw const FormatException('Pagination must be an object.');
    }
    final pagination = paginationJson is Map<String, dynamic>
        ? Pagination._fromJson(paginationJson)
        : null;

    return (data, metadata, pagination);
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

  static int _descriptorInt(Object? value, String key) =>
      _exactJsonInt(value, 'Metadata $key');

  static int _exactJsonInt(Object? value, String label) {
    if (value is _JsonNumber) {
      final integer = int.tryParse(value.source);
      if (integer != null &&
          BigInt.tryParse(value.source) == BigInt.from(integer)) {
        return integer;
      }
    }
    throw FormatException('$label must be an exactly representable integer.');
  }

  /// Decode rows from field-code keyed objects to positional arrays.
  static List<List<dynamic>> _decodePositionalRows(
    dynamic group,
    List<Metadata> descriptors,
    Map<String, int> fieldTypes,
  ) {
    if (group is! List) {
      throw const FormatException('Group must be an array');
    }

    final positionalRows = <List<dynamic>>[];
    for (final rowObj in group) {
      if (rowObj is! Map<String, dynamic>) {
        throw const FormatException('Row must be an object');
      }

      // Convert keyed row to positional row using descriptor order
      final row = <dynamic>[];
      for (final field in descriptors.skip(1)) {
        if (!rowObj.containsKey(field.c)) {
          throw FormatException(
            'Row ${positionalRows.length} is missing projected field "${field.c}".',
          );
        }
        row.add(_convertValue(rowObj[field.c], fieldTypes[field.c]!));
      }

      // Check for extra fields not in descriptors
      for (final key in rowObj.keys) {
        if (!fieldTypes.containsKey(key)) {
          throw FormatException('Missing descriptor for field $key.');
        }
      }

      positionalRows.add(row);
    }
    return positionalRows;
  }

  /// Decode system response rows that have no descriptors.
  static List<List<dynamic>> _decodeSystemRows(dynamic group) {
    if (group is! List) {
      throw const FormatException('Group must be an array');
    }

    final rows = <List<dynamic>>[];
    for (final row in group) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Row must be an object');
      }

      // Convert to positional format with ordinary values
      final positionalRow = <dynamic>[];
      for (final value in row.values) {
        positionalRow.add(_ordinaryValue(value));
      }
      rows.add(positionalRow);
    }
    return rows;
  }

  // Converts an exact JSON number according to its declared field type.
  static dynamic _convertValue(dynamic value, int dataType) {
    if (value == null) return null;
    if (value is List) {
      return value.map((item) => _convertValue(item, dataType)).toList();
    }
    if (dataType == 7) return _exactDocumentValue(value);
    if (dataType == 3) {
      if (value is! _JsonNumber) {
        throw FormatException('INT64 must be a JSON number');
      }
      // The token has already passed JSON syntax validation.
      // Keep exact Numeric conversion for decimals and exponent notation.
      final token = value.source;
      final BigInt integer;
      if (!token.contains('.') &&
          !token.contains('e') &&
          !token.contains('E')) {
        integer = BigInt.parse(token);
      } else {
        final numeric = Numeric.parse(token);
        if (!numeric.isInteger) {
          throw FormatException('INT64 must be an integer');
        }
        integer = numeric.toBigInt();
      }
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

// Detach JSON containers from the caller and make every nested level read-only.
dynamic _snapshotValue(dynamic value) {
  if (value is Uint8List) {
    return Uint8List.fromList(value).asUnmodifiableView();
  }
  if (value is List<int>) return List<int>.unmodifiable(value);
  if (value is List<double>) return List<double>.unmodifiable(value);
  if (value is List<num>) return List<num>.unmodifiable(value);
  if (value is List<bool>) return List<bool>.unmodifiable(value);
  if (value is List<String>) return List<String>.unmodifiable(value);
  if (value is List<BigInt>) return List<BigInt>.unmodifiable(value);
  if (value is List<Numeric>) return List<Numeric>.unmodifiable(value);
  if (value is List<DateTime>) return List<DateTime>.unmodifiable(value);
  if (value is List) {
    return List<dynamic>.unmodifiable(value.map(_snapshotValue));
  }
  if (value is Map<String, dynamic>) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries) entry.key: _snapshotValue(entry.value),
    });
  }
  if (value is Map) {
    return Map<dynamic, dynamic>.unmodifiable({
      for (final entry in value.entries) entry.key: _snapshotValue(entry.value),
    });
  }
  return value;
}

final class _JsonNumber {
  const _JsonNumber(this.source);
  final String source;
}

// Delegate unescaping an individual escaped string to dart:convert.
dynamic _decodeExactJson(String input) => _ExactReader(input).read();

final class _ExactReader {
  _ExactReader(this.text);
  final String text;
  int pos = 0;
  int get c => pos == text.length ? -1 : text.codeUnitAt(pos);
  Never invalid() => throw FormatException('Invalid JSON at character $pos.');
  void space() {
    while (true) {
      final u = c;
      if (u != 32 && u != 9 && u != 10 && u != 13) return;
      pos++;
    }
  }

  bool take(int code) {
    if (c != code) return false;
    pos++;
    return true;
  }

  void need(int code) {
    if (!take(code)) invalid();
  }

  dynamic read() {
    final result = value(0);
    space();
    if (pos != text.length) invalid();
    return result;
  }

  dynamic value(int depth) {
    if (depth > 512) invalid();
    space();
    switch (c) {
      case 123:
        pos++;
        final map = <String, dynamic>{};
        space();
        if (take(125)) return map;
        do {
          space();
          final name = string();
          space();
          if (map.containsKey(name)) invalid();
          need(58);
          map[name] = value(depth + 1);
          space();
        } while (take(44));
        need(125);
        return map;
      case 91:
        pos++;
        final list = <dynamic>[];
        space();
        if (take(93)) return list;
        do {
          list.add(value(depth + 1));
          space();
        } while (take(44));
        need(93);
        return list;
      case 34:
        return string();
      case 116:
        literal('true');
        return true;
      case 102:
        literal('false');
        return false;
      case 110:
        literal('null');
        return null;
      default:
        return number();
    }
  }

  void literal(String word) {
    if (!text.startsWith(word, pos)) invalid();
    pos += word.length;
  }

  String string() {
    final begin = pos;
    need(34);
    bool hasEscapes = false;
    while (pos < text.length) {
      final u = text.codeUnitAt(pos++);
      if (u == 34) {
        if (hasEscapes) return jsonDecode(text.substring(begin, pos)) as String;
        return text.substring(begin + 1, pos - 1);
      }
      if (u < 32) invalid();
      if (u == 92) {
        hasEscapes = true;
        if (pos >= text.length) invalid();
        pos++;
      }
    }
    invalid();
  }

  void digits() {
    final begin = pos;
    while (pos < text.length) {
      final u = text.codeUnitAt(pos);
      if (u < 48 || u > 57) break;
      pos++;
    }
    if (begin == pos) invalid();
  }

  _JsonNumber number() {
    final begin = pos;
    take(45);
    if (!take(48)) digits();
    if (take(46)) digits();
    if (take(69) || take(101)) {
      if (!take(43)) take(45);
      digits();
    }
    return _JsonNumber(text.substring(begin, pos));
  }
}

final _maxSafeJsonInteger = (BigInt.one << 53) - BigInt.one;

dynamic _exactDocumentValue(dynamic value) {
  if (value is _JsonNumber) {
    final s = value.source;
    if (s.contains('.') || s.contains('e') || s.contains('E')) {
      return Numeric.parse(s);
    }
    final n = BigInt.parse(s);
    return n.abs() <= _maxSafeJsonInteger ? n.toInt() : n;
  }
  if (value is List) return value.map(_exactDocumentValue).toList();
  if (value is Map<String, dynamic>) {
    return value.map((key, item) => MapEntry(key, _exactDocumentValue(item)));
  }
  return value;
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
    int readCount(String key) {
      final value = DataModel._exactJsonInt(json[key], 'Pagination $key');
      if (value < 0) {
        throw FormatException('Pagination $key must be non-negative.');
      }
      return value;
    }

    final Object? hasMore = json['has_more'];
    if (hasMore != null && hasMore is! bool) {
      throw const FormatException('Pagination has_more must be a boolean.');
    }
    return Pagination(
      limit: readCount('limit'),
      offset: readCount('offset'),
      total: json['total'] == null ? null : readCount('total'),
      hasMore: hasMore as bool?,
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
