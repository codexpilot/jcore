/// Type registry with lookup by ID.
library;

import 'package:jcore/models.dart';

/// Type registry with lookup by ID.
class TypeXRegistry {
  TypeXRegistry();

  Map<int, TypeX> _byId = {};

  /// Look up type by ID.
  ///
  /// Returns null if not found.
  TypeX? byId(int id) => _byId[id];

  /// Get all active type IDs.
  Iterable<int> get ids => _byId.keys;

  /// Get all active types.
  Iterable<TypeX> get all => _byId.values;

  /// Check if a type ID is active.
  bool contains(int id) => _byId.containsKey(id);

  /// Activate types in this registry.
  void activate(List<TypeX> types) {
    _byId = {for (final t in types) t.i: t};
  }

  /// Clear all types from this registry.
  void clear() {
    _byId = {};
  }
}
