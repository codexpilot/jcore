/// Collection view mode configuration for adaptive layouts.
library;

/// View mode codes for collection display.
///
/// Codes are stable identifiers. A horizontal carousel scrolls within one Bar.
abstract final class CollectionViewMode {
  static const int list = 1;
  static const int grid = 2;
  static const int table = 3;
  static const int carousel = 4;

  static int minimumBars(int mode) => mode == carousel ? 1 : mode;

  static bool isValid(int mode) => mode >= list && mode <= carousel;

  static String name(int mode) {
    switch (mode) {
      case list:
        return 'List';
      case grid:
        return 'Grid';
      case table:
        return 'Table';
      case carousel:
        return 'Carousel';
      default:
        throw ArgumentError('Invalid collection view mode: $mode');
    }
  }
}

/// Collection view configuration defining adaptive layout behavior.
///
/// Specifies which view modes are allowed, the default mode preference,
/// and which fields to display in each view type.
final class CollectionView {
  const CollectionView({
    required this.modes,
    required this.defaultMode,
    required this.titleField,
    required this.supportingFields,
    this.tableHorizontalScroll = true,
  });

  /// Allowed view mode codes (subset of [1, 2, 3, 4]).
  final List<int> modes;

  /// Default mode: either 'auto' or one of the allowed mode codes.
  /// When 'auto', the system selects based on available bars.
  /// When a specific code, that view is forced regardless of width.
  final Object defaultMode; // String ('auto') or int (1, 2, 3, or 4)

  /// Field key to use as the primary title/label in all views.
  final String titleField;

  /// Additional field keys to display in List and Grid views.
  /// Must not include the title field.
  final List<String> supportingFields;

  /// Allow Table columns to scroll horizontally when they exceed the Panel.
  /// When false, all columns share the visible width.
  final bool tableHorizontalScroll;

  /// Whether the default mode is Auto (adaptive).
  bool get isAuto => defaultMode == 'auto';

  /// Get the forced mode code, or null if Auto.
  int? get forcedMode => defaultMode is int ? defaultMode as int : null;

  factory CollectionView.fromJson(Map<String, dynamic> json, String path) {
    final modesList = json['modes'];
    if (modesList is! List || modesList.isEmpty) {
      throw FormatException('$path.modes: Expected non-empty array');
    }

    final modes = <int>[];
    final seenModes = <int>{};
    for (final item in modesList) {
      if (item is! int) {
        throw FormatException('$path.modes: Expected array of integers');
      }
      if (!CollectionViewMode.isValid(item)) {
        throw FormatException(
          '$path.modes: Invalid mode $item, must be 1, 2, 3, or 4',
        );
      }
      if (!seenModes.add(item)) {
        throw FormatException('$path.modes: Duplicate mode $item');
      }
      modes.add(item);
    }

    final defaultMode = json['defaultMode'];
    if (defaultMode == null) {
      // Allow omitted defaultMode, treat as 'auto'
    } else if (defaultMode == 'auto') {
      // Valid
    } else if (defaultMode is int) {
      if (!modes.contains(defaultMode)) {
        throw FormatException(
          '$path.defaultMode: Mode $defaultMode not in allowed modes',
        );
      }
    } else {
      throw FormatException(
        '$path.defaultMode: Expected "auto" or integer, got ${defaultMode.runtimeType}',
      );
    }

    final titleField = json['titleField'];
    if (titleField is! String || titleField.trim().isEmpty) {
      throw FormatException('$path.titleField: Expected non-empty string');
    }

    final supportingList = json['supportingFields'];
    if (supportingList is! List) {
      throw FormatException('$path.supportingFields: Expected array');
    }

    final supportingFields = <String>[];
    final seenFields = <String>{};
    for (final item in supportingList) {
      if (item is! String || item.trim().isEmpty) {
        throw FormatException(
          '$path.supportingFields: Expected non-empty strings',
        );
      }
      if (!seenFields.add(item)) {
        throw FormatException(
          '$path.supportingFields: Duplicate field "$item"',
        );
      }
      if (item == titleField) {
        throw FormatException(
          '$path.supportingFields: Cannot include titleField "$titleField"',
        );
      }
      supportingFields.add(item);
    }

    final horizontalScroll = json.containsKey('tableHorizontalScroll')
        ? json['tableHorizontalScroll']
        : true;
    if (horizontalScroll is! bool) {
      throw FormatException('$path.tableHorizontalScroll: Expected boolean');
    }

    return CollectionView(
      modes: List.unmodifiable(modes),
      defaultMode: defaultMode ?? 'auto',
      titleField: titleField,
      supportingFields: List.unmodifiable(supportingFields),
      tableHorizontalScroll: horizontalScroll,
    );
  }

  /// Validate this collection view configuration.
  List<String> validate(String path, List<String> availableFields) {
    final errors = <String>[];

    if (modes.isEmpty) {
      errors.add('$path.modes: At least one mode required');
    }

    final seenModes = <int>{};
    for (final mode in modes) {
      if (!CollectionViewMode.isValid(mode)) {
        errors.add('$path.modes: Invalid mode $mode');
      }
      if (!seenModes.add(mode)) {
        errors.add('$path.modes: Duplicate mode $mode');
      }
    }

    if (defaultMode != 'auto' && defaultMode is int) {
      if (!modes.contains(defaultMode)) {
        errors.add('$path.defaultMode: Mode $defaultMode not in allowed modes');
      }
    } else if (defaultMode != 'auto' && defaultMode is! int) {
      errors.add('$path.defaultMode: Must be "auto" or an integer mode');
    }

    if (titleField.trim().isEmpty) {
      errors.add('$path.titleField: Cannot be empty');
    }

    if (!availableFields.contains(titleField)) {
      errors.add(
        '$path.titleField: Field "$titleField" not found in panel fields',
      );
    }

    final seenFields = <String>{};
    for (final field in supportingFields) {
      if (!seenFields.add(field)) {
        errors.add('$path.supportingFields: Duplicate field "$field"');
      }
      if (field == titleField) {
        errors.add(
          '$path.supportingFields: Cannot include titleField "$titleField"',
        );
      }
      if (!availableFields.contains(field)) {
        errors.add(
          '$path.supportingFields: Field "$field" not found in panel fields',
        );
      }
    }

    return errors;
  }
}
