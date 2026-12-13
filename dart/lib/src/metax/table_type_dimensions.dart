import 'metax_models.dart';

/// Parsed dimensions from a TypeX table type name.
///
/// Name format: "Scope · Algorithm · DataType · Structure, logging"
/// Example: "Private · Auto-inc · BIGINT · Flat, log on"
class TableTypeDimensions {
  const TableTypeDimensions({
    required this.scope,
    required this.algorithm,
    required this.dataType,
    required this.structure,
  });

  final String scope; // Private, Main
  final String algorithm; // Custom, Auto-inc, Epoch-SS
  final String dataType; // INTEGER, BIGINT, UUID
  final String structure; // Flat, log off; Flat, log on; etc.

  /// Parse dimensions from TypeX name field.
  ///
  /// Returns null if name doesn't match expected format.
  static TableTypeDimensions? parse(String name) {
    final parts = name.split(' · ');
    if (parts.length < 4) return null;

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

/// A single option within a dimension.
class DimensionOption {
  const DimensionOption({
    required this.value,
    required this.label,
    this.description,
  });

  final String value;
  final String label;
  final String? description;
}

/// Catalog of all available dimension options extracted from TypeX entries.
class DimensionCatalog {
  const DimensionCatalog({
    required this.scopes,
    required this.algorithms,
    required this.dataTypes,
    required this.structures,
  });

  final List<DimensionOption> scopes;
  final List<DimensionOption> algorithms;
  final List<DimensionOption> dataTypes;
  final List<DimensionOption> structures;

  /// Extract unique dimension options from TypeX catalog.
  static DimensionCatalog fromTypeXEntries(List<TypeXEntry> entries) {
    final scopes = <String>{};
    final algorithms = <String>{};
    final dataTypes = <String>{};
    final structures = <String>{};

    for (final entry in entries) {
      if (!entry.isActive) continue;

      final dims = TableTypeDimensions.parse(entry.name);
      if (dims == null) continue;

      scopes.add(dims.scope);
      algorithms.add(dims.algorithm);
      dataTypes.add(dims.dataType);
      structures.add(dims.structure);
    }

    return DimensionCatalog(
      scopes:
          scopes
              .map(
                (s) => DimensionOption(
                  value: s,
                  label: s,
                  description: _syncDescription(s),
                ),
              )
              .toList()
            ..sort((a, b) => a.value.compareTo(b.value)),
      algorithms:
          algorithms
              .map(
                (a) => DimensionOption(
                  value: a,
                  label: a,
                  description: _algorithmDescription(a),
                ),
              )
              .toList()
            ..sort((a, b) => a.value.compareTo(b.value)),
      dataTypes:
          dataTypes
              .map(
                (d) => DimensionOption(
                  value: d,
                  label: d,
                  description: _dataTypeDescription(d),
                ),
              )
              .toList()
            ..sort(
              (a, b) =>
                  _dataTypeOrder(a.value).compareTo(_dataTypeOrder(b.value)),
            ),
      structures:
          structures
              .map(
                (s) => DimensionOption(
                  value: s,
                  label: s,
                  description: _structureDescription(s),
                ),
              )
              .toList()
            ..sort((a, b) => a.value.compareTo(b.value)),
    );
  }

  static String? _syncDescription(String sync) {
    return switch (sync) {
      'Private' => 'Local only, no synchronization',
      'Protected' => 'Synced, editable only on root server',
      'Synced-Native' => 'Synced, editable only on native server',
      'Synced-Native-Main' => 'Synced, editable on native and root servers',
      _ => null,
    };
  }

  static String? _algorithmDescription(String algorithm) {
    return switch (algorithm) {
      'Custom' => 'You provide record IDs',
      'Auto-inc' => 'Database generates sequential IDs',
      'Epoch-SS' => 'Timestamp-based IDs with serial',
      _ => null,
    };
  }

  static String? _dataTypeDescription(String dataType) {
    return switch (dataType) {
      'INTEGER' => '32-bit (up to 2.1 billion)',
      'BIGINT' => '64-bit (recommended)',
      'UUID' => 'Globally unique identifiers',
      _ => null,
    };
  }

  static String? _structureDescription(String structure) {
    if (structure.contains('Flat') && structure.contains('log off')) {
      return 'Simple table, no change tracking';
    } else if (structure.contains('Flat') && structure.contains('log on')) {
      return 'Simple table with history';
    } else if (structure.contains('Recursive') &&
        structure.contains('log off')) {
      return 'Hierarchical, no tracking';
    } else if (structure.contains('Recursive') &&
        structure.contains('log on')) {
      return 'Hierarchical with history';
    }
    return null;
  }

  static int _dataTypeOrder(String dataType) {
    return switch (dataType) {
      'INTEGER' => 0,
      'BIGINT' => 1,
      'UUID' => 2,
      _ => 99,
    };
  }
}
