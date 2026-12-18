import 'typex.dart';

/// Parsed dimensions from a TypeX table type name.
///
/// Name format: "Scope · Algorithm · DataType · Structure, logging"
class TableTypeDimensions {
  const TableTypeDimensions({
    required this.scope,
    required this.algorithm,
    required this.dataType,
    required this.structure,
  });

  final String scope;
  final String algorithm; // Custom, Auto-inc, Epoch-SS
  final String dataType; // INTEGER, BIGINT, UUID
  final String structure; // Flat, log off; Flat, log on; etc.

  /// Only active group 4 rows describe a TableX type.
  static TableTypeDimensions? fromTypeX(TypeXMetadata entry) =>
      entry.group == 4 && entry.active == 1 ? parse(entry.name) : null;

  /// Parse dimensions from TypeX name field.
  ///
  /// Returns null if name doesn't match expected format.
  static TableTypeDimensions? parse(String name) {
    final parts = name.split(' · ');
    if (parts.length != 4 || parts.any((part) => part.trim().isEmpty)) {
      return null;
    }

    final scope = parts[0].trim();
    final algorithm = parts[1].trim();
    final dataType = parts[2].trim();
    // parts[3] is "Structure, logging" - keep as-is
    final structure = parts[3].trim();

    return TableTypeDimensions(
      scope: scope,
      algorithm: algorithm,
      dataType: dataType,
      structure: structure,
    );
  }

  @override
  String toString() => '$scope · $algorithm · $dataType · $structure';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TableTypeDimensions &&
          runtimeType == other.runtimeType &&
          scope == other.scope &&
          algorithm == other.algorithm &&
          dataType == other.dataType &&
          structure == other.structure;

  @override
  int get hashCode =>
      scope.hashCode ^
      algorithm.hashCode ^
      dataType.hashCode ^
      structure.hashCode;
}
