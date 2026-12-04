/// Parameter registry with lookup by query and code.
library;

import 'package:jcore/metax.dart';

/// Parameter registry with lookup by query and code.
class ParamRegistry {
  ParamRegistry();

  Map<int, List<ParamX>> _byQuery = {};
  Map<int, Map<String, ParamX>> _byQueryCode = {};

  /// Get all parameters for a query.
  List<ParamX> byQuery(int queryId) => _byQuery[queryId] ?? const [];

  /// Look up parameter by query ID and code.
  ParamX? byCode(int queryId, String code) => _byQueryCode[queryId]?[code];

  /// Get all active query IDs that have parameters.
  Iterable<int> get queryIds => _byQuery.keys;

  /// Activate parameters in this registry.
  void activate(List<ParamX> params) {
    _byQuery = {};
    _byQueryCode = {};
    for (final param in params) {
      _byQuery.putIfAbsent(param.qxi, () => []).add(param);
      _byQueryCode.putIfAbsent(param.qxi, () => {})[param.c] = param;
    }
  }

  /// Clear all parameters from this registry.
  void clear() {
    _byQuery = {};
    _byQueryCode = {};
  }
}
