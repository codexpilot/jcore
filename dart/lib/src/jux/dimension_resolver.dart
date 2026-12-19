/// Pure dimension resolver for multi-axis TypeX selection.
library;

import 'dimension_set.dart';

/// Resolution state for a single axis.
class AxisResolution {
  const AxisResolution({
    required this.axisKey,
    required this.availableOptions,
    required this.selectedOption,
    required this.isForced,
    required this.isPinned,
  });

  /// Axis key this resolution applies to.
  final String axisKey;

  /// Option keys available for this axis given current constraints.
  final List<String> availableOptions;

  /// Currently selected option key, or null if waiting for choice.
  final String? selectedOption;

  /// Whether the selection was forced (only one available option).
  final bool isForced;

  /// Whether this axis is pinned to another field's value.
  final bool isPinned;

  /// Whether this axis is waiting for user choice.
  bool get isWaiting => selectedOption == null && !isPinned;

  /// Whether this axis has a valid selection.
  bool get isResolved => selectedOption != null;
}

/// Complete resolution result for a dimension set.
class DimensionResolution {
  const DimensionResolution({
    required this.axes,
    required this.candidateCount,
    required this.resolvedId,
    required this.catalogMismatch,
  });

  /// Resolution state for each axis in order.
  final List<AxisResolution> axes;

  /// Number of candidate rows that match current selections.
  final int candidateCount;

  /// Exact TypeX ID if resolution is complete and unique, else null.
  final int? resolvedId;

  /// True if the draft ID is active but missing from the dimension set.
  final bool catalogMismatch;

  /// Whether resolution is complete (all axes resolved).
  bool get isComplete => axes.every((a) => a.isResolved);

  /// Whether resolution yields a unique match.
  bool get isUnique => candidateCount == 1 && resolvedId != null;

  /// Whether any axis is waiting for user choice.
  bool get isWaiting => axes.any((a) => a.isWaiting);
}

/// Pure resolver for dimension-based TypeX selection.
///
/// Resolves available options for each axis given active TypeX IDs, draft state,
/// user preferences, and pin constraints. Never mutates inputs or synthesizes IDs.
class DimensionResolver {
  const DimensionResolver();

  /// Resolve dimension set state given current constraints.
  ///
  /// - [dimensionSet]: The dimension set definition
  /// - [activeIds]: Active authorized TypeX IDs in this group
  /// - [draftId]: Current draft TypeX ID, used to initialize preferences
  /// - [preferences]: Explicit user choices per axis (preserved separately from forced values)
  /// - [pinValues]: Values from pinned sibling fields
  ///
  /// Returns complete resolution state including per-axis options and final ID if unique.
  DimensionResolution resolve({
    required DimensionSet dimensionSet,
    required Set<int> activeIds,
    int? draftId,
    Map<String, String>? preferences,
    Map<String, String>? pinValues,
  }) {
    // 1. Filter rows to only those with active IDs
    final activeRows = dimensionSet.rows
        .where((row) => activeIds.contains(row.i))
        .toList();

    // Check for catalog mismatch: draft ID is active but not in dimension set
    final catalogMismatch = draftId != null &&
        activeIds.contains(draftId) &&
        !dimensionSet.rows.any((r) => r.i == draftId);

    // 2. Initialize preferences from draft row if present and not mismatched
    final effectivePreferences = <String, String>{...?preferences};
    if (draftId != null && !catalogMismatch) {
      final draftRow = dimensionSet.rows.where((r) => r.i == draftId).singleOrNull;
      if (draftRow != null) {
        // Initialize preferences from draft, but don't override explicit preferences
        for (final axis in dimensionSet.axes) {
          effectivePreferences.putIfAbsent(
            axis.key,
            () => draftRow.values[axis.key]!,
          );
        }
      }
    }

    // 3. Apply pins and build resolution state
    var remainingRows = activeRows;
    final resolutions = <AxisResolution>[];
    final appliedSelections = <String, String>{};

    for (final axis in dimensionSet.axes) {
      // Check if this axis is pinned
      final pinValue = pinValues?[axis.key];
      final isPinned = pinValue != null;

      if (isPinned) {
        // Pinned: use pin value and filter rows
        appliedSelections[axis.key] = pinValue;
        remainingRows = remainingRows
            .where((row) => row.values[axis.key] == pinValue)
            .toList();

        // Available options are just the pinned value (if valid)
        final availableOptions = remainingRows.isNotEmpty ? [pinValue] : <String>[];

        resolutions.add(AxisResolution(
          axisKey: axis.key,
          availableOptions: availableOptions,
          selectedOption: pinValue,
          isForced: false,
          isPinned: true,
        ));
      } else {
        // Not pinned: derive available options from remaining rows
        final availableOptions = remainingRows
            .map((row) => row.values[axis.key]!)
            .toSet()
            .toList();

        // Determine selection
        String? selectedOption;
        bool isForced = false;

        if (availableOptions.isEmpty) {
          // No options available (previous constraints eliminated all rows)
          selectedOption = null;
        } else if (availableOptions.length == 1) {
          // Only one option: forced
          selectedOption = availableOptions.first;
          isForced = true;
        } else {
          // Multiple options: use preference if valid
          final pref = effectivePreferences[axis.key];
          if (pref != null && availableOptions.contains(pref)) {
            selectedOption = pref;
          }
          // else: waiting for choice (selectedOption remains null)
        }

        resolutions.add(AxisResolution(
          axisKey: axis.key,
          availableOptions: availableOptions,
          selectedOption: selectedOption,
          isForced: isForced,
          isPinned: false,
        ));

        // If we have a selection, apply it and filter rows
        if (selectedOption != null) {
          appliedSelections[axis.key] = selectedOption;
          remainingRows = remainingRows
              .where((row) => row.values[axis.key] == selectedOption)
              .toList();
        } else {
          // Waiting for choice: remaining rows include all possibilities
          // Don't filter further
        }
      }
    }

    // 4. Determine final ID if resolution is complete and unique
    int? resolvedId;
    if (resolutions.every((a) => a.isResolved) && remainingRows.length == 1) {
      resolvedId = remainingRows.first.i;
    }

    return DimensionResolution(
      axes: resolutions,
      candidateCount: remainingRows.length,
      resolvedId: resolvedId,
      catalogMismatch: catalogMismatch,
    );
  }

  /// Resolve with a changed preference for one axis.
  ///
  /// Convenience method that updates preferences and re-resolves.
  /// Recomputes from the beginning as required by the resolution rules.
  DimensionResolution resolveWithChoice({
    required DimensionSet dimensionSet,
    required Set<int> activeIds,
    int? draftId,
    Map<String, String>? preferences,
    Map<String, String>? pinValues,
    required String axisKey,
    required String optionKey,
  }) {
    final updatedPreferences = <String, String>{
      ...?preferences,
      axisKey: optionKey,
    };
    return resolve(
      dimensionSet: dimensionSet,
      activeIds: activeIds,
      draftId: draftId,
      preferences: updatedPreferences,
      pinValues: pinValues,
    );
  }
}
