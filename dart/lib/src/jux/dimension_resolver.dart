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

  /// The authorized catalog and the published coordinates disagree.
  final bool catalogMismatch;

  /// Whether resolution is complete (all axes resolved).
  bool get isComplete => axes.isNotEmpty && axes.every((a) => a.isResolved);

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
    final byId = {for (final row in dimensionSet.rows) row.i: row};
    final mismatch = activeIds.any((id) => !byId.containsKey(id));
    final draft = activeIds.contains(draftId) ? byId[draftId] : null;
    final pins = pinValues ?? const <String, String>{};
    final choices = <String, String>{...?draft?.values, ...?preferences};

    // Apply every pin before projecting any editable axis, even a later one.
    var remaining = dimensionSet.rows
        .where(
          (row) =>
              activeIds.contains(row.i) &&
              pins.entries.every((pin) => row.values[pin.key] == pin.value),
        )
        .toList();
    final results = <AxisResolution>[];
    var waiting = false;
    for (final axis in dimensionSet.axes) {
      final pinned = pins.containsKey(axis.key);
      final available = <String>[];
      if (!waiting || pinned) {
        final present = remaining.map((row) => row.values[axis.key]).toSet();
        for (final option in axis.options) {
          if (present.contains(option.key)) available.add(option.key);
        }
      }
      final forced = !pinned && available.length == 1;
      final preferred = pinned ? pins[axis.key] : choices[axis.key];
      final selected = forced
          ? available.single
          : available.contains(preferred)
          ? preferred
          : null;
      results.add(
        AxisResolution(
          axisKey: axis.key,
          availableOptions: available,
          selectedOption: selected,
          isForced: forced,
          isPinned: pinned,
        ),
      );
      if (selected == null) {
        waiting = true;
      } else if (!pinned) {
        remaining = remaining
            .where((row) => row.values[axis.key] == selected)
            .toList();
      }
    }
    return DimensionResolution(
      axes: results,
      candidateCount: remaining.length,
      resolvedId: !mismatch && !waiting && results.isNotEmpty
          ? remaining.singleOrNull?.i
          : null,
      catalogMismatch: mismatch,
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
