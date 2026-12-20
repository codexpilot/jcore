/// Dimension set types for multi-axis TypeX selection.
library;

import 'ux_identity.dart';

/// A dimension set defining a multi-axis coordinate space for TypeX selection.
///
/// Each dimension set maps to a TypeX group and defines ordered axes with
/// discrete options. Rows define the valid combinations (sparse coverage).
final class DimensionSet {
  const DimensionSet({
    required this.typexGroup,
    required this.axes,
    required this.rows,
  });

  /// TypeX group ID this dimension set covers.
  final int typexGroup;

  /// Ordered axes defining the dimensions of this space.
  final List<DimensionAxis> axes;

  /// Sparse rows defining valid coordinate combinations.
  final List<DimensionRow> rows;

  factory DimensionSet.fromJson(Map<String, dynamic> json, String key) {
    final typexGroup = json['typexGroup'];
    if (typexGroup is! int || typexGroup <= 0) {
      throw FormatException('$key.typexGroup: Expected positive integer');
    }

    final axesList = json['axes'];
    if (axesList is! List || axesList.isEmpty) {
      throw FormatException('$key.axes: Expected non-empty array');
    }

    final axes = <DimensionAxis>[];
    final axisKeys = <String>{};
    for (var i = 0; i < axesList.length; i++) {
      final item = axesList[i];
      if (item is! Map<String, dynamic>) {
        throw FormatException('$key.axes[$i]: Expected object');
      }
      final axis = DimensionAxis.fromJson(item, '$key.axes[$i]');
      if (!axisKeys.add(axis.key)) {
        throw FormatException('$key.axes: Duplicate axis key "${axis.key}"');
      }
      axes.add(axis);
    }

    final rowsList = json['rows'];
    if (rowsList is! List || rowsList.isEmpty) {
      throw FormatException('$key.rows: Expected non-empty array');
    }

    final rows = <DimensionRow>[];
    final rowIds = <int>{};
    final rowTuples = <String>{};
    for (var i = 0; i < rowsList.length; i++) {
      final item = rowsList[i];
      if (item is! Map<String, dynamic>) {
        throw FormatException('$key.rows[$i]: Expected object');
      }
      final row = DimensionRow.fromJson(item, '$key.rows[$i]', axisKeys);
      for (final axis in axes) {
        if (!axis.options.any((item) => item.key == row.values[axis.key])) {
          throw FormatException(
            '$key.rows[$i].values.${axis.key}: Unknown option',
          );
        }
      }
      if (!rowIds.add(row.i)) {
        throw FormatException('$key.rows: Duplicate ID ${row.i}');
      }
      // Check for duplicate tuples (same values in axis order)
      final tuple = axes.map((a) => row.values[a.key]).join(':');
      if (!rowTuples.add(tuple)) {
        throw FormatException(
          '$key.rows: Duplicate coordinate tuple at ID ${row.i}',
        );
      }
      rows.add(row);
    }

    return DimensionSet(
      typexGroup: typexGroup,
      axes: List.unmodifiable(axes),
      rows: List.unmodifiable(rows),
    );
  }

  /// Validate this dimension set.
  List<String> validate(String path) {
    final errors = <String>[];

    if (typexGroup <= 0) {
      errors.add('$path.typexGroup: Must be positive');
    }

    if (axes.isEmpty) {
      errors.add('$path.axes: At least one axis required');
    }

    final axisKeys = <String>{};
    for (var i = 0; i < axes.length; i++) {
      final axis = axes[i];
      if (!axisKeys.add(axis.key)) {
        errors.add('$path.axes: Duplicate axis key "${axis.key}"');
      }
      errors.addAll(axis.validate('$path.axes[$i]'));
    }

    if (rows.isEmpty) {
      errors.add('$path.rows: At least one row required');
    }

    final rowIds = <int>{};
    final rowTuples = <String>{};
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (!rowIds.add(row.i)) {
        errors.add('$path.rows: Duplicate ID ${row.i}');
      }
      errors.addAll(row.validate('$path.rows[$i]', axisKeys));
      // Check tuple uniqueness
      final tuple = axes.map((a) => row.values[a.key]).join(':');
      if (!rowTuples.add(tuple)) {
        errors.add('$path.rows[$i]: Duplicate coordinate tuple');
      }
    }

    return errors;
  }
}

/// A single dimension (axis) in a dimension set.
final class DimensionAxis {
  const DimensionAxis({
    required this.key,
    required this.label,
    required this.options,
    this.style,
    this.textKey,
  });

  /// Unique axis identifier within the dimension set.
  final String key;

  /// Display label for this axis.
  final String label;

  /// Ordered discrete options for this axis.
  final List<DimensionOption> options;

  /// Optional presentation style hint ('dropdown', 'combo', 'buttons').
  final String? style;

  /// Optional text key override for localization lookup.
  final String? textKey;

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives
  /// `dimension.<dimensionSet>.<key>`.
  /// Fallback is [label].
  UxTextReference textReference(String dimensionSet) {
    final base = textKey ?? 'dimension.$dimensionSet.$key';
    return UxTextReference.single(base, label);
  }

  factory DimensionAxis.fromJson(Map<String, dynamic> json, String path) {
    final key = json['key'];
    if (key is! String || key.trim().isEmpty) {
      throw FormatException('$path.key: Expected non-empty string');
    }

    final label = json['label'];
    if (label is! String || label.trim().isEmpty) {
      throw FormatException('$path.label: Expected non-empty string');
    }

    final optionsList = json['options'];
    if (optionsList is! List || optionsList.isEmpty) {
      throw FormatException('$path.options: Expected non-empty array');
    }

    final options = <DimensionOption>[];
    final optionKeys = <String>{};
    for (var i = 0; i < optionsList.length; i++) {
      final item = optionsList[i];
      if (item is! Map<String, dynamic>) {
        throw FormatException('$path.options[$i]: Expected object');
      }
      final option = DimensionOption.fromJson(item, '$path.options[$i]');
      if (!optionKeys.add(option.key)) {
        throw FormatException(
          '$path.options: Duplicate option key "${option.key}"',
        );
      }
      options.add(option);
    }

    final style = json['style'];
    if (style != null &&
        !const {'dropdown', 'combo', 'buttons'}.contains(style)) {
      throw FormatException('$path.style: Expected dropdown, combo or buttons');
    }

    final textKey = validateTextKey(json['textKey'], path);
    return DimensionAxis(
      key: key,
      label: label,
      options: List.unmodifiable(options),
      style: style as String?,
      textKey: textKey,
    );
  }

  /// Validate this axis.
  List<String> validate(String path) {
    final errors = <String>[];

    if (key.trim().isEmpty) {
      errors.add('$path.key: Cannot be empty');
    }

    if (label.trim().isEmpty) {
      errors.add('$path.label: Cannot be empty');
    }

    if (options.isEmpty) {
      errors.add('$path.options: At least one option required');
    }

    final optionKeys = <String>{};
    for (var i = 0; i < options.length; i++) {
      final option = options[i];
      if (!optionKeys.add(option.key)) {
        errors.add('$path.options: Duplicate option key "${option.key}"');
      }
      errors.addAll(option.validate('$path.options[$i]'));
    }

    if (style != null) {
      if (!['dropdown', 'combo', 'buttons'].contains(style)) {
        errors.add(
          '$path.style: Must be "dropdown", "combo", or "buttons", got "$style"',
        );
      }
    }

    return errors;
  }
}

/// A single option within a dimension axis.
final class DimensionOption {
  const DimensionOption({
    required this.key,
    required this.label,
    this.textKey,
  });

  /// Unique option identifier within the axis.
  final String key;

  /// Display label for this option.
  final String label;

  /// Optional text key override for localization lookup.
  final String? textKey;

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives
  /// `dimension.<dimensionSet>.<axisKey>.option.<key>`.
  /// Fallback is [label].
  UxTextReference textReference({
    required String dimensionSet,
    required String axisKey,
  }) {
    final base = textKey ?? 'dimension.$dimensionSet.$axisKey.option.$key';
    return UxTextReference.single(base, label);
  }

  factory DimensionOption.fromJson(Map<String, dynamic> json, String path) {
    final key = json['key'];
    if (key is! String || key.trim().isEmpty) {
      throw FormatException('$path.key: Expected non-empty string');
    }

    final label = json['label'];
    if (label is! String || label.trim().isEmpty) {
      throw FormatException('$path.label: Expected non-empty string');
    }

    final textKey = validateTextKey(json['textKey'], path);
    return DimensionOption(key: key, label: label, textKey: textKey);
  }

  /// Validate this option.
  List<String> validate(String path) {
    final errors = <String>[];

    if (key.trim().isEmpty) {
      errors.add('$path.key: Cannot be empty');
    }

    if (label.trim().isEmpty) {
      errors.add('$path.label: Cannot be empty');
    }

    return errors;
  }
}

/// A single row defining a valid coordinate combination and its TypeX ID.
final class DimensionRow {
  const DimensionRow({required this.i, required this.values});

  /// TypeX ID for this coordinate combination.
  final int i;

  /// Map from axis key to option key defining this row's coordinates.
  final Map<String, String> values;

  factory DimensionRow.fromJson(
    Map<String, dynamic> json,
    String path,
    Set<String> axisKeys,
  ) {
    final i = json['i'];
    if (i is! int) {
      throw FormatException('$path.i: Expected integer');
    }

    final values = json['values'];
    if (values is! Map<String, dynamic>) {
      throw FormatException('$path.values: Expected object');
    }

    final valueMap = <String, String>{};
    for (final entry in values.entries) {
      if (entry.value is! String) {
        throw FormatException(
          '$path.values.${entry.key}: Expected string value',
        );
      }
      valueMap[entry.key] = entry.value as String;
    }

    // Check that all axis keys are present
    for (final axisKey in axisKeys) {
      if (!valueMap.containsKey(axisKey)) {
        throw FormatException('$path.values: Missing axis "$axisKey"');
      }
    }

    // Check for extra keys
    for (final key in valueMap.keys) {
      if (!axisKeys.contains(key)) {
        throw FormatException('$path.values: Unknown axis "$key"');
      }
    }

    return DimensionRow(i: i, values: Map.unmodifiable(valueMap));
  }

  /// Validate this row against the given axis keys.
  List<String> validate(String path, Set<String> axisKeys) {
    final errors = <String>[];

    // Check all axes are covered
    for (final axisKey in axisKeys) {
      if (!values.containsKey(axisKey)) {
        errors.add('$path.values: Missing axis "$axisKey"');
      }
    }

    // Check no extra axes
    for (final key in values.keys) {
      if (!axisKeys.contains(key)) {
        errors.add('$path.values: Unknown axis "$key"');
      }
    }

    return errors;
  }
}
