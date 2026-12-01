/// Data type catalog and registry (DataTypeX).
///
/// DataTypeX uses direct IDs for base types (0-8) and range-based encoding
/// for parameterized types:
///
/// - Base types: 0-8 (9 types)
///   - 0: BOOLEAN, 1: SMALLINT, 2: INT32, 3: INT64
///   - 4: DATETIME, 5: TIME, 6: UUID, 7: JSONB, 8: BINARY
///
/// - TEXT range: 10000-19999
///   - 10000: unlimited TEXT
///   - 10001-19999: TEXT(1) through TEXT(9999)
///   - Formula: 10000 + length
///
/// - NUMERIC range: 20000-29999
///   - 20000: unlimited NUMERIC
///   - 20100-29999: NUMERIC(precision, scale)
///   - Formula: 20000 + precision * 100 + scale
///   - Constraints: 1 <= precision <= 99, 0 <= scale <= precision
///
/// These IDs and formulas are shared across language ports (Dart, Go, etc.)
/// and align with the AIX database catalog (cox.datatypex).
library;

/// Integer IDs for the DataTypeX catalog.
abstract final class DataType {
  static const int boolean = 0;
  static const int smallint = 1;
  static const int int16 = smallint;
  static const int int32 = 2;
  static const int int64 = 3;
  static const int datetime = 4;
  static const int time = 5;
  static const int uuid = 6;
  static const int jsonb = 7;
  static const int binary = 8;
  static const int numeric = 20000;
  static const int text = 10000;

  /// All base IDs in catalog order.
  static List<int> get values => DataTypeRegistry.types;

  /// Returns [id] if it identifies a base type.
  static int? fromId(int id) => DataTypeRegistry.fromId(id);

  /// Looks up a base ID by catalog name, including the INT16 alias.
  static int? fromName(String name) => DataTypeRegistry.fromName(name);

  /// Looks up a base ID by PostgreSQL type name.
  static int? fromPostgresType(String name) =>
      DataTypeRegistry.fromPostgresType(name);
}

/// Lookup, encoding, decoding, and validation for the current catalog.
abstract final class DataTypeRegistry {
  /// First assigned registry ID (base types start at 0).
  static const int firstId = DataType.boolean;

  /// Last assigned base type ID before the TEXT and NUMERIC ranges.
  static const int lastId = DataType.binary;

  static const _baseTypes = <int, ({String name, String postgresType})>{
    DataType.boolean: (name: 'BOOLEAN', postgresType: 'boolean'),
    DataType.smallint: (name: 'SMALLINT', postgresType: 'smallint'),
    DataType.int32: (name: 'INT32', postgresType: 'integer'),
    // INT64 is the first match for PostgreSQL bigint.
    DataType.int64: (name: 'INT64', postgresType: 'bigint'),
    DataType.datetime: (name: 'DATETIME', postgresType: 'bigint'),
    DataType.time: (name: 'TIME', postgresType: 'bigint'),
    DataType.uuid: (name: 'UUID', postgresType: 'uuid'),
    DataType.jsonb: (name: 'JSONB', postgresType: 'jsonb'),
    DataType.binary: (name: 'BINARY', postgresType: 'bytea'),
    DataType.numeric: (name: 'NUMERIC', postgresType: 'numeric'),
    DataType.text: (name: 'TEXT', postgresType: 'text'),
  };

  /// All base IDs in catalog order.
  static final List<int> types = List.unmodifiable(_baseTypes.keys);

  /// Returns [id] if it identifies a base type.
  static int? fromId(int id) => _baseTypes.containsKey(id) ? id : null;

  /// Returns the canonical name of a base type ID.
  static String? nameOf(int id) => _baseTypes[id]?.name;

  /// Looks up a base ID by canonical name or alias.
  static int? fromName(String name) {
    final normalized = name.trim().toUpperCase();
    if (normalized == 'INT16') return DataType.smallint;
    for (final type in _baseTypes.entries) {
      if (type.value.name == normalized) return type.key;
    }
    return null;
  }

  /// Looks up a base ID by PostgreSQL type name.
  static int? fromPostgresType(String name) {
    final normalized = name.trim().toLowerCase();
    if (normalized == 'int2') return DataType.smallint;
    if (normalized == 'int4' || normalized == 'int') return DataType.int32;
    if (normalized == 'int8') return DataType.int64;
    for (final type in _baseTypes.entries) {
      if (type.value.postgresType == normalized) return type.key;
    }
    return null;
  }

  /// Checks whether an ID belongs to this catalog.
  static bool contains(int id) => isValid(id);

  /// Checks whether an ID identifies a base or parameterized type.
  static bool isValid(int id) =>
      fromId(id) != null || isValidNumeric(id) || isValidText(id);

  /// Checks whether an ID identifies unlimited or parameterized NUMERIC.
  static bool isValidNumeric(int typeId) {
    if (typeId == DataType.numeric) return true;
    if (typeId < 20100 || typeId > 29999) return false;

    final offset = typeId - DataType.numeric;
    final precision = offset ~/ 100;
    final scale = offset % 100;
    return precision >= 1 && precision <= 99 && scale <= precision;
  }

  /// Encodes NUMERIC as 20000 + precision * 100 + scale.
  static int encodeNumeric({int? precision, int? scale}) {
    if (precision == null && scale == null) return DataType.numeric;
    if (precision == null) {
      throw ArgumentError('Precision is required when scale is specified');
    }
    if (precision < 1 || precision > 99) {
      throw ArgumentError('NUMERIC precision must be 1-99, got: $precision');
    }
    final actualScale = scale ?? 0;
    if (actualScale < 0 || actualScale > precision) {
      throw ArgumentError(
        'NUMERIC scale must be 0-$precision, got: $actualScale',
      );
    }
    return DataType.numeric + precision * 100 + actualScale;
  }

  /// Decodes precision and scale from a NUMERIC ID.
  static ({int? precision, int? scale})? decodeNumeric(int typeId) {
    if (!isValidNumeric(typeId)) return null;
    if (typeId == DataType.numeric) return (precision: null, scale: null);

    final offset = typeId - DataType.numeric;
    return (precision: offset ~/ 100, scale: offset % 100);
  }

  /// Checks whether an ID identifies unlimited or length-parameterized TEXT.
  static bool isValidText(int typeId) =>
      typeId == DataType.text || (typeId >= 10001 && typeId <= 19999);

  /// Encodes TEXT as 10000 + length.
  static int encodeText({int? length}) {
    if (length == null) return DataType.text;
    if (length < 1 || length > 9999) {
      throw ArgumentError('TEXT length must be 1-9999, got: $length');
    }
    return DataType.text + length;
  }

  /// Decodes a TEXT length. Null means unlimited TEXT or an invalid ID.
  static int? decodeText(int typeId) {
    if (!isValidText(typeId) || typeId == DataType.text) return null;
    return typeId - DataType.text;
  }

  /// Returns a PostgreSQL type declaration for a catalog ID.
  static String? postgresType(int typeId) {
    final base = _baseTypes[typeId];
    if (base != null) return base.postgresType;

    final numeric = decodeNumeric(typeId);
    if (numeric != null) {
      final precision = numeric.precision;
      return precision == null
          ? 'numeric'
          : 'numeric($precision,${numeric.scale})';
    }

    final textLength = decodeText(typeId);
    return textLength == null ? null : 'varchar($textLength)';
  }
}
