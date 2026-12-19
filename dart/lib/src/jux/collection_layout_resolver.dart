/// Pure collection layout resolver for adaptive view mode selection.
library;

import '../data/numeric.dart';
import 'collection_view.dart';

/// Result of collection layout resolution.
class CollectionLayoutResolution {
  const CollectionLayoutResolution({
    required this.mode,
    required this.minimumBodyWidth,
    this.gridColumns,
  });

  /// Selected view mode (1=List, 2=Grid, 3=Table).
  final int mode;

  /// Minimum width the collection body needs to display this mode.
  final double minimumBodyWidth;

  /// Number of grid columns (only for Grid mode).
  final int? gridColumns;

  /// Whether this is List mode.
  bool get isList => mode == CollectionViewMode.list;

  /// Whether this is Grid mode.
  bool get isGrid => mode == CollectionViewMode.grid;

  /// Whether this is Table mode.
  bool get isTable => mode == CollectionViewMode.table;
}

/// Pure resolver for collection view layout.
///
/// Implements adaptive mode selection based on available width, bar units,
/// capacity constraints, and user preference (Auto or forced mode).
class CollectionLayoutResolver {
  const CollectionLayoutResolver();

  /// Resolve collection layout given constraints.
  ///
  /// - [visibleWidth]: Visible pane width in dp (W in algorithm)
  /// - [barSpan]: Effective bar span in dp (B in algorithm)
  /// - [allowedModes]: Allowed mode codes from collectionView.modes
  /// - [preference]: User preference - either 'auto' or a mode code (1, 2, 3)
  /// - [inheritedCapacity]: Optional inherited capacity in bars (C in algorithm)
  ///
  /// Returns layout resolution including selected mode and minimum body width.
  CollectionLayoutResolution resolve({
    required double visibleWidth,
    required double barSpan,
    required List<int> allowedModes,
    required Object preference,
    int? inheritedCapacity,
  }) {
    // Validate inputs
    assert(allowedModes.isNotEmpty, 'Must have at least one allowed mode');
    assert(
      allowedModes.every((m) => CollectionViewMode.isValid(m)),
      'All modes must be valid (1, 2, or 3)',
    );
    assert(
      preference == 'auto' ||
          (preference is int && allowedModes.contains(preference)),
      'Preference must be "auto" or an allowed mode',
    );

    // Defer layout if width not available
    if (visibleWidth <= 0) {
      return CollectionLayoutResolution(
        mode: allowedModes.first,
        minimumBodyWidth: 0,
      );
    }

    // Calculate available bars
    final width = Numeric.from(visibleWidth);
    final span = Numeric.from(barSpan);
    final ten = BigInt.from(10);
    var bars =
        ((width.scaledValue * ten.pow(span.scale)) ~/
                (span.scaledValue * ten.pow(width.scale)))
            .toInt();
    if (inheritedCapacity != null) {
      bars = bars < inheritedCapacity ? bars : inheritedCapacity;
    }

    // Select mode based on preference
    final int selectedMode;
    if (preference == 'auto') {
      // Auto: select best fitting mode
      final fittingModes = allowedModes.where((m) => m <= bars).toList();
      if (fittingModes.isNotEmpty) {
        selectedMode = fittingModes.reduce((a, b) => a > b ? a : b); // max
      } else {
        selectedMode = allowedModes.reduce((a, b) => a < b ? a : b); // min
      }
    } else {
      // Forced mode
      selectedMode = preference as int;
    }

    // Calculate minimum body width
    var minimumWidth = visibleWidth > selectedMode * barSpan
        ? visibleWidth
        : selectedMode * barSpan;

    if (inheritedCapacity != null &&
        inheritedCapacity > 0 &&
        inheritedCapacity < selectedMode) {
      final scaledWidth = visibleWidth * selectedMode / inheritedCapacity;
      minimumWidth = minimumWidth > scaledWidth ? minimumWidth : scaledWidth;
    }

    // Calculate grid columns if Grid mode
    int? gridColumns;
    if (selectedMode == CollectionViewMode.grid) {
      gridColumns = bars >= 2 ? bars : 2;
    }

    return CollectionLayoutResolution(
      mode: selectedMode,
      minimumBodyWidth: minimumWidth,
      gridColumns: gridColumns,
    );
  }

  /// Convenience method to resolve with Auto preference.
  CollectionLayoutResolution resolveAuto({
    required double visibleWidth,
    required double barSpan,
    required List<int> allowedModes,
    int? inheritedCapacity,
  }) {
    return resolve(
      visibleWidth: visibleWidth,
      barSpan: barSpan,
      allowedModes: allowedModes,
      preference: 'auto',
      inheritedCapacity: inheritedCapacity,
    );
  }

  /// Convenience method to resolve with forced mode preference.
  CollectionLayoutResolution resolveForced({
    required double visibleWidth,
    required double barSpan,
    required List<int> allowedModes,
    required int forcedMode,
    int? inheritedCapacity,
  }) {
    assert(
      allowedModes.contains(forcedMode),
      'Forced mode must be in allowed modes',
    );
    return resolve(
      visibleWidth: visibleWidth,
      barSpan: barSpan,
      allowedModes: allowedModes,
      preference: forcedMode,
      inheritedCapacity: inheritedCapacity,
    );
  }
}
