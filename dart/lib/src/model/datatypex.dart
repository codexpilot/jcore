/// Data type catalog constants (DataTypeX).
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

/// First assigned registry ID (base types start at 0).
const int dataTypeFirstId = 0;

/// Last assigned base type ID before the TEXT and NUMERIC ranges.
const int dataTypeLastId = 8;

/// Base offset for TEXT types (10000).
const int textBase = 10000;

/// Base offset for NUMERIC types (20000).
const int numericBase = 20000;

/// Base type definitions with canonical names and PostgreSQL types.
const baseTypes = <int, ({String name, String postgresType})>{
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
  numericBase: (name: 'NUMERIC', postgresType: 'numeric'),
  textBase: (name: 'TEXT', postgresType: 'text'),
};

/// All base type IDs in catalog order.
final List<int> dataTypes = List.unmodifiable(baseTypes.keys);
