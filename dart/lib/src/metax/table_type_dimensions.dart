import '../model/table_type_dimensions.dart';
import '../model/typex.dart';

export '../model/table_type_dimensions.dart';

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
  static DimensionCatalog fromTypeXEntries(Iterable<TypeXMetadata> entries) {
    final scopes = <String>{};
    final algorithms = <String>{};
    final dataTypes = <String>{};
    final structures = <String>{};

    for (final entry in entries) {
      final dims = TableTypeDimensions.fromTypeX(entry);
      if (dims == null) continue;

      scopes.add(dims.scope);
      algorithms.add(dims.algorithm);
      dataTypes.add(dims.dataType);
      structures.add(dims.structure);
    }

    return DimensionCatalog(
      scopes: scopes.map((s) => DimensionOption(value: s, label: s)).toList()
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
