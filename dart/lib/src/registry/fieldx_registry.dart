/// Field registry with lookup by ID and model.
library;

import 'package:jcore/metax.dart';

/// Field registry with lookup by ID and model.
class FieldXRegistry {
  FieldXRegistry();

  Map<int, FieldX> _byId = {};
  Map<int, List<FieldX>> _byModel = {};

  /// Look up field by ID.
  ///
  /// Returns null if not found.
  FieldX? byId(int id) => _byId[id];

  /// Get all fields for a model, ordered by field ID.
  ///
  /// Returns empty list if model has no fields.
  List<FieldX> byModel(int modelId) => _byModel[modelId] ?? const [];

  /// Get all active field IDs.
  Iterable<int> get ids => _byId.keys;

  /// Get all active fields.
  Iterable<FieldX> get all => _byId.values;

  /// Check if a field ID is active.
  bool contains(int id) => _byId.containsKey(id);

  /// Activate fields in this registry.
  void activate(List<FieldX> fields) {
    _byId = {for (final f in fields) f.i: f};
    _byModel = {};
    for (final field in fields) {
      _byModel.putIfAbsent(field.mxi, () => []).add(field);
    }
    // Sort fields by ID within each model
    for (final list in _byModel.values) {
      list.sort((a, b) => a.i.compareTo(b.i));
    }
  }

  /// Clear all fields from this registry.
  void clear() {
    _byId = {};
    _byModel = {};
  }
}
