/// Data type registry for lookup, encoding, and validation.
library;

import '../model/datatypex.dart';

/// Lookup, encoding, decoding, and validation for the DataTypeX catalog.
abstract final class DataTypeRegistry {
  /// First assigned registry ID (base types start at 0).
  static const int firstId = dataTypeFirstId;

  /// Last assigned base type ID before the TEXT and NUMERIC ranges.
  static const int lastId = dataTypeLastId;

  /// All base IDs in catalog order.
  static final List<int> types = dataTypes;

  /// Returns [id] if it identifies a base type.
  static int? fromId(int id) => baseTypes.containsKey(id) ? id : null;

  /// Returns the canonical name of a base type ID.
  static String? nameOf(int id) => baseTypes[id]?.name;

  /// Looks up a base ID by canonical name or alias.
  static int? fromName(String name) {
    final normalized = name.trim().toUpperCase();
    if (normalized == 'INT16') return 1;
    for (final type in baseTypes.entries) {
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
    for (final type in baseTypes.entries) {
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
    if (typeId == numericBase) return true;
    if (typeId < 20100 || typeId > 29999) return false;

    final offset = typeId - numericBase;
    final precision = offset ~/ 100;
    final scale = offset % 100;
    return precision >= 1 && precision <= 99 && scale <= precision;
  }

  /// Encodes NUMERIC as 20000 + precision * 100 + scale.
  static int encodeNumeric({int? precision, int? scale}) {
    if (precision == null && scale == null) return numericBase;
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
    return numericBase + precision * 100 + actualScale;
  }

  /// Decodes precision and scale from a NUMERIC ID.
  static ({int? precision, int? scale})? decodeNumeric(int typeId) {
    if (!isValidNumeric(typeId)) return null;
    if (typeId == numericBase) return (precision: null, scale: null);

    final offset = typeId - numericBase;
    return (precision: offset ~/ 100, scale: offset % 100);
  }

  /// Checks whether an ID identifies unlimited or length-parameterized TEXT.
  static bool isValidText(int typeId) => typeId >= textBase && typeId <= 19999;

  /// Encodes TEXT as 10000 + length.
  static int encodeText({int? length}) {
    if (length == null) return textBase;
    if (length < 1 || length > 9999) {
      throw ArgumentError('TEXT length must be 1-9999, got: $length');
    }
    return textBase + length;
  }

  /// Decodes a TEXT length. Null means unlimited TEXT or an invalid ID.
  static int? decodeText(int typeId) {
    if (!isValidText(typeId) || typeId == textBase) return null;
    return typeId - textBase;
  }

  /// Returns a PostgreSQL type declaration for a catalog ID.
  static String? postgresType(int typeId) {
    final base = baseTypes[typeId];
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
