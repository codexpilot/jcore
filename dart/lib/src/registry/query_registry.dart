/// Query registry with lookup by ID and code.
library;

import 'package:jcore/metax.dart';

/// Query registry with lookup by ID and code.
class QueryRegistry {
  QueryRegistry();

  Map<int, QueryX> _byId = {};
  Map<String, QueryX> _byCode = {};

  /// Look up query by ID.
  QueryX? byId(int id) => _byId[id];

  /// Look up query by code.
  QueryX? byCode(String code) => _byCode[code];

  /// Get all active query IDs.
  Iterable<int> get ids => _byId.keys;

  /// Get all active queries.
  Iterable<QueryX> get all => _byId.values;

  /// Check if a query ID is active.
  bool contains(int id) => _byId.containsKey(id);

  /// Activate queries in this registry.
  void activate(List<QueryX> queries) {
    _byId = {for (final q in queries) q.i: q};
    _byCode = {for (final q in queries) q.c: q};
  }

  /// Clear all queries from this registry.
  void clear() {
    _byId = {};
    _byCode = {};
  }
}
