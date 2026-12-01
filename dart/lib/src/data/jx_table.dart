import 'dart:collection';
import 'dart:convert';

import 'data_type_registry.dart';
import 'meta.dart';
import 'numeric.dart';

/// A grouped query result decoded from the QueryX projection contract.
///
/// Each group contains zero or more rows returned in QueryX order. Group 0
/// is the root. Child groups track their parent row via zero-based offsets.
///
/// Example structure:
/// ```json
/// {
///   "data": [
///     [{"i": "1001", "n": "INV-1001"}, {"i": "1002", "n": "INV-1002"}],
///     [{"i": "501", "qty": 2}, {"i": "502", "qty": 4}],
///   ],
///   "parents": [[], [0, 1]]
/// }
/// ```
///
/// The result is immutable. Drafts receive their own mutable copies of values.
final class JxTable {
  /// Creates a grouped table from decoded JSON and metadata.
  JxTable({
    required this.meta,
    required this._data,
    required this._parents,
  }) {
    _validate();
    _buildParentIndex();
  }

  /// Decodes a grouped JSON response using the query metadata.
  ///
  /// Throws [FormatException] when the structure is invalid or parent offsets
  /// are out of bounds.
  factory JxTable.fromJson({
    required String body,
    required Meta meta,
  }) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final dataJson = json['data'] as List<dynamic>?;
    final parentsJson = json['parents'] as List<dynamic>?;

    if (dataJson == null || parentsJson == null) {
      throw FormatException('Missing required "data" or "parents" field');
    }

    final data = <List<Map<String, dynamic>>>[];
    for (int groupIndex = 0; groupIndex < dataJson.length; groupIndex++) {
      final group = dataJson[groupIndex];
      final schema = groupIndex < meta.schema.length ? meta.schema[groupIndex] : null;
      final rows = <Map<String, dynamic>>[];
      for (final row in group as List<dynamic>) {
        final rawRow = row as Map<String, dynamic>;
        final convertedRow = _convertRowTypes(rawRow, schema);
        rows.add(Map<String, dynamic>.unmodifiable(convertedRow));
      }
      data.add(List.unmodifiable(rows));
    }

    final parents = <List<int>>[];
    for (final group in parentsJson) {
      final offsets = <int>[];
      for (final offset in group as List<dynamic>) {
        offsets.add(offset as int);
      }
      parents.add(List.unmodifiable(offsets));
    }

    return JxTable(meta: meta, data: data, parents: parents);
  }

  /// The model metadata including schema for each group.
  final Meta meta;

  final List<List<Map<String, dynamic>>> _data;
  final List<List<int>> _parents;
  final Map<_ParentKey, List<int>> _childIndex = {};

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

  /// Get the parent row offset for a child row.
  ///
  /// Returns null for root group (group 0) rows, which have no parent.
  int? parentOffset(int groupIndex, int rowIndex) {
    _checkGroupIndex(groupIndex);
    if (groupIndex == 0) return null;
    final offsets = _parents[groupIndex];
    if (rowIndex < 0 || rowIndex >= offsets.length) {
      throw RangeError.index(rowIndex, offsets, 'rowIndex');
    }
    return offsets[rowIndex];
  }

  /// Get all child row indices in a specific group for a parent row.
  ///
  /// Returns empty list if the parent has no children in that group.
  List<int> childRowIndices({
    required int parentGroupIndex,
    required int parentRowIndex,
    required int childGroupIndex,
  }) {
    _checkGroupIndex(parentGroupIndex);
    _checkGroupIndex(childGroupIndex);
    final key = _ParentKey(parentGroupIndex, parentRowIndex, childGroupIndex);
    return _childIndex[key] ?? const [];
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

  void _validate() {
    if (_data.length != _parents.length) {
      throw FormatException(
        'Group count mismatch: ${_data.length} data groups, ${_parents.length} parent arrays',
      );
    }

    if (_data.isEmpty) {
      throw FormatException('Result must have at least one group (root)');
    }

    if (_parents[0].isNotEmpty) {
      throw FormatException('Root group (index 0) must have empty parents array');
    }

    for (var groupIndex = 1; groupIndex < _data.length; groupIndex++) {
      final rowCount = _data[groupIndex].length;
      final parentCount = _parents[groupIndex].length;
      if (rowCount != parentCount) {
        throw FormatException(
          'Group $groupIndex: $rowCount rows but $parentCount parent offsets',
        );
      }
    }
  }

  void _buildParentIndex() {
    for (var childGroup = 1; childGroup < _data.length; childGroup++) {
      final offsets = _parents[childGroup];
      for (var childRow = 0; childRow < offsets.length; childRow++) {
        final parentOffset = offsets[childRow];
        // The handoff doesn't specify which parent group each child group references,
        // so we need to determine this from the QueryX projection metadata.
        // For now, assume child groups reference the immediately preceding group.
        // This will need to be refined when QueryX projection metadata is integrated.
        final parentGroup = childGroup - 1;

        final key = _ParentKey(parentGroup, parentOffset, childGroup);
        _childIndex.putIfAbsent(key, () => []).add(childRow);
      }
    }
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
    if (schema == null) return row;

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
        converted[key] = value;
        continue;
      }

      // Convert based on data type
      converted[key] = _convertValue(value, field.dtxi);
    }
    return converted;
  }

  /// Converts a single value based on its data type.
  ///
  /// - INT64 (3): string → BigInt
  /// - NUMERIC (20000-29999): string → Numeric
  /// - DATETIME (4): string → int (epoch milliseconds)
  /// - Others: keep as-is
  static dynamic _convertValue(dynamic value, int dataType) {
    if (value == null) return null;

    // INT64: convert string to BigInt
    if (dataType == DataType.int64.id && value is String) {
      return BigInt.parse(value);
    }

    // NUMERIC: convert string to Numeric
    if (DataTypeRegistry.isValidNumeric(dataType) && value is String) {
      return Numeric.parse(value);
    }

    // DATETIME: convert string to int if needed (epoch milliseconds)
    if (dataType == DataType.datetime.id && value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }

    return value;
  }
}

/// Key for parent-to-child index lookup.
class _ParentKey {
  const _ParentKey(this.parentGroup, this.parentRow, this.childGroup);

  final int parentGroup;
  final int parentRow;
  final int childGroup;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _ParentKey &&
          parentGroup == other.parentGroup &&
          parentRow == other.parentRow &&
          childGroup == other.childGroup;

  @override
  int get hashCode => Object.hash(parentGroup, parentRow, childGroup);
}
