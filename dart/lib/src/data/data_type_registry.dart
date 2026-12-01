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

/// Lookup, encoding, decoding, and validation for the current catalog.
abstract final class DataTypeRegistry {
  /// First assigned registry ID (base types start at 0).
  static const int firstId = 0;

  /// Last assigned base type ID before the TEXT and NUMERIC ranges.
  static const int lastId = 8;

  static const int _textBase = 10000;
  static const int _numericBase = 20000;

  static const _baseTypes = <int, ({String name, String postgresType})>{
    0: (name: 'BOOLEAN', postgresType: 'boolean'),
    1: (name: 'SMALLINT', postgresType: 'smallint'),
    2: (name: 'INT32', postgresType: 'integer'),
    // INT64 is the first match for PostgreSQL bigint.
    3: (name: 'INT64', postgresType: 'bigint'),
    4: (name: 'DATETIME', postgresType: 'bigint'),
    5: (name: 'TIME', postgresType: 'bigint'),
    6: (name: 'UUID', postgresType: 'uuid'),
    7: (name: 'JSONB', postgresType: 'jsonb'),
    8: (name: 'BINARY', postgresType: 'bytea'),
    _numericBase: (name: 'NUMERIC', postgresType: 'numeric'),
    _textBase: (name: 'TEXT', postgresType: 'text'),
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
    if (normalized == 'INT16') return 1;
    for (final type in _baseTypes.entries) {
      if (type.value.name == normalized) return type.key;
    }
    return null;
  }

  /// Looks up a base ID by PostgreSQL type name.
  static int? fromPostgresType(String name) {
    final normalized = name.trim().toLowerCase();
    if (normalized == 'int2') return 1;
    if (normalized == 'int4' || normalized == 'int') return 2;
    if (normalized == 'int8') return 3;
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
    if (typeId == _numericBase) return true;
    if (typeId < 20100 || typeId > 29999) return false;

    final offset = typeId - _numericBase;
    final precision = offset ~/ 100;
    final scale = offset % 100;
    return precision >= 1 && precision <= 99 && scale <= precision;
  }

  /// Encodes NUMERIC as 20000 + precision * 100 + scale.
  static int encodeNumeric({int? precision, int? scale}) {
    if (precision == null && scale == null) return _numericBase;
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
    return _numericBase + precision * 100 + actualScale;
  }

  /// Decodes precision and scale from a NUMERIC ID.
  static ({int? precision, int? scale})? decodeNumeric(int typeId) {
    if (!isValidNumeric(typeId)) return null;
    if (typeId == _numericBase) return (precision: null, scale: null);

    final offset = typeId - _numericBase;
    return (precision: offset ~/ 100, scale: offset % 100);
  }

  /// Checks whether an ID identifies unlimited or length-parameterized TEXT.
  static bool isValidText(int typeId) => typeId >= _textBase && typeId <= 19999;

  /// Encodes TEXT as 10000 + length.
  static int encodeText({int? length}) {
    if (length == null) return _textBase;
    if (length < 1 || length > 9999) {
      throw ArgumentError('TEXT length must be 1-9999, got: $length');
    }
    return _textBase + length;
  }

  /// Decodes a TEXT length. Null means unlimited TEXT or an invalid ID.
  static int? decodeText(int typeId) {
    if (!isValidText(typeId) || typeId == _textBase) return null;
    return typeId - _textBase;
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
