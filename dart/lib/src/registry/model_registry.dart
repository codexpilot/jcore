/// Model registry with lookup by ID, name, and code.
library;

import 'package:jcore/models.dart';

/// Model registry with lookup by ID, name, and code.
class ModelRegistry {
  ModelRegistry();

  Map<int, ModelX> _byId = {};
  Map<String, List<int>> _byName = {};
  Map<String, ModelX> _byCode = {};

  /// Look up model by ID.
  ///
  /// Returns null if not found.
  ModelX? byId(int id) => _byId[id];

  /// Look up model by name.
  ///
  /// Throws [ArgumentError] if the name is ambiguous (multiple models with
  /// the same name exist in the active scope).
  ///
  /// Returns null if not found.
  ModelX? byName(String name) {
    final ids = _byName[name];
    if (ids == null || ids.isEmpty) return null;
    if (ids.length > 1) {
      throw ArgumentError(
        'Ambiguous model name "$name": matches ${ids.length} models '
        '(IDs: ${ids.join(", ")})',
      );
    }
    return _byId[ids.first];
  }

  /// Look up model by code.
  ///
  /// Returns null if not found.
  ModelX? byCode(String code) => _byCode[code];

  /// Get all active model IDs.
  Iterable<int> get ids => _byId.keys;

  /// Get all active models.
  Iterable<ModelX> get all => _byId.values;

  /// Check if a model ID is active.
  bool contains(int id) => _byId.containsKey(id);

  /// Activate models in this registry.
  void activate(
    Map<int, ModelX> byId,
    Map<String, List<int>> nameMap,
    Map<String, ModelX> codeMap,
  ) {
    _byId = byId;
    _byName = nameMap;
    _byCode = codeMap;
  }

  /// Clear all models from this registry.
  void clear() {
    _byId = {};
    _byName = {};
    _byCode = {};
  }
}
