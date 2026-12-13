part of 'db_context.dart';

enum _ReadShape { flat, composed, paged }

class _ReadRequest {
  final int queryId;
  final _ReadShape shape;
  final Map<String, dynamic> args;

  _ReadRequest(this.queryId, this.shape, this.args);

  @override
  bool operator ==(Object other) =>
      other is _ReadRequest &&
      queryId == other.queryId &&
      shape == other.shape &&
      _deepEquals(args, other.args);

  @override
  int get hashCode => Object.hash(queryId, shape, _deepEqualsHash(args));

  /// Deep equality check that preserves value types and structure.
  bool _deepEquals(dynamic a, dynamic b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return a == b;

    // Handle BigInt
    if (a is BigInt && b is BigInt) return a == b;
    if (a is BigInt || b is BigInt) return false;

    // Handle Numeric
    if (a is Numeric && b is Numeric) return a == b;
    if (a is Numeric || b is Numeric) return false;

    // Handle numbers
    if (a is num && b is num) return a == b;
    if (a is num || b is num) return false;

    // Handle strings
    if (a is String && b is String) return a == b;
    if (a is String || b is String) return false;

    // Handle booleans
    if (a is bool && b is bool) return a == b;
    if (a is bool || b is bool) return false;

    // Handle Lists - order matters
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is List || b is List) return false;

    // Handle Maps - key order does not matter
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key)) return false;
        if (!_deepEquals(a[key], b[key])) return false;
      }
      return true;
    }

    return false;
  }

  int _deepEqualsHash(dynamic value) {
    if (value == null) return 0;
    if (value is BigInt) return value.hashCode;
    if (value is Numeric) return value.hashCode;
    if (value is num || value is String || value is bool) return value.hashCode;
    if (value is List) {
      return Object.hashAll(value.map(_deepEqualsHash));
    }
    if (value is Map) {
      // Sort keys for consistent hash regardless of order
      final sortedKeys = value.keys.toList()
        ..sort((a, b) => a.toString().compareTo(b.toString()));
      return Object.hashAll(
        sortedKeys.map((k) => Object.hash(k, _deepEqualsHash(value[k]))),
      );
    }
    return value.hashCode;
  }
}

extension _DbContextQueries on DbContext {
  // Session projections may register model bindings without a runtime
  // QueryX/ParamX catalog. Their gateway accepts flat operation parameters.
  Map<String, dynamic> _requestFor(
    int id,
    QueryX? query,
    Map<String, dynamic> op,
    dynamic data,
  ) {
    if (query != null) return _encodeQuery(query, op, data);
    final binding = _modelQueries[id];
    if (binding == null ||
        binding.invalidatesModelIds.isNotEmpty ||
        data is! List ||
        data.isNotEmpty) {
      throw ArgumentError('Unavailable model read: $id');
    }
    return Map.of(op);
  }

  Future<DataModel> _executeQuery(
    int queryId,
    Map<String, dynamic> op,
    dynamic data,
    bool cache,
  ) async {
    final query = queries.byId(queryId);
    final request = _requestFor(queryId, query, op, data);
    final binding = modelQuery(queryId);
    if (query?.isSet == true) {
      final scope = _scope;
      final result = await _executeModel(queryId, request);
      _requireScope(scope);
      if (result.isSuccess) markQueryWritten(queryId);
      return result;
    }

    if (cache &&
        op.isEmpty &&
        binding != null &&
        binding.refreshesCache &&
        binding.composedGroupIds.isEmpty &&
        _modelCache.containsKey(binding.modelId)) {
      final snapshot = _modelQueries.containsKey(queryId)
          ? await refreshModel(binding.modelId)
          : await _refreshSnapshot(
              binding,
              () => _executeModel(queryId, request),
            );
      return snapshot.root;
    }

    return _readOnce(
      _ReadRequest(queryId, _ReadShape.flat, _canonicalizeArgs(op)),
      () => _executeModel(queryId, request),
    );
  }

  Future<List<DataModel>> _executeComposedQuery(
    int queryId,
    Map<String, dynamic> op,
    dynamic data,
    bool cache,
  ) async {
    final query = queries.byId(queryId);
    final request = _requestFor(queryId, query, op, data);
    final binding = modelQuery(queryId);
    if (query?.isSet == true) {
      final scope = _scope;
      final result = await _executeComposedModel(queryId, request);
      _requireScope(scope);
      if (result.isNotEmpty && result.every((group) => group.isSuccess)) {
        markQueryWritten(queryId);
      }
      return result;
    }

    if (cache &&
        op.isEmpty &&
        binding != null &&
        binding.refreshesCache &&
        binding.composedGroupIds.isNotEmpty &&
        _modelCache.containsKey(binding.modelId)) {
      return (await refreshModel(binding.modelId)).groups;
    }

    return _readOnce(
      _ReadRequest(queryId, _ReadShape.composed, _canonicalizeArgs(op)),
      () => _executeComposedModel(queryId, request),
    );
  }

  Future<PagedQueryResult> _executePagedQuery(
    int queryId,
    Map<String, dynamic> op,
  ) async {
    final query = _requireQuery(queryId);
    if (!query.isGet || !query.isPaged) {
      throw ArgumentError.value(queryId, 'queryId', 'Expected a paged GET');
    }
    final request = _encodeQuery(query, op, const []);
    final service = _queryService;
    if (service == null) {
      throw StateError('No query service set. Call setQueryService() first.');
    }
    return _readOnce(
      _ReadRequest(queryId, _ReadShape.paged, _canonicalizeArgs(op)),
      () => service.executePagedQuery(queryId, request),
    );
  }

  QueryX _requireQuery(int queryId) =>
      queries.byId(queryId) ??
      (throw ArgumentError('Query not found: $queryId'));

  Map<String, dynamic> _encodeQuery(
    QueryX query,
    Map<String, dynamic> op,
    dynamic data,
  ) {
    final queryParams = params.byQuery(query.i);
    _validateParams(op, queryParams);
    _validateRequestShape(query, data);
    return JxCodec.encodeRequest(op, data, queryParams);
  }

  Future<T> _readOnce<T extends Object>(
    _ReadRequest request,
    Future<T> Function() fetch,
  ) async {
    final existing = _inflightRequests[request];
    if (existing != null) return await existing as T;
    final scope = _scope;
    final pending = () async {
      final result = await fetch();
      _requireScope(scope);
      return result;
    }();
    _inflightRequests[request] = pending;
    try {
      return await pending;
    } finally {
      if (identical(_inflightRequests[request], pending)) {
        _inflightRequests.remove(request);
      }
    }
  }

  /// Canonicalize args for cache key comparison.
  Map<String, dynamic> _canonicalizeArgs(Map<String, dynamic> args) {
    // Create a new map with sorted keys and canonicalized values
    final canonical = <String, dynamic>{};
    final sortedKeys = args.keys.toList()..sort();
    for (final key in sortedKeys) {
      canonical[key] = _canonicalizeValue(args[key]);
    }
    return canonical;
  }

  dynamic _canonicalizeValue(dynamic value) {
    if (value == null) return null;
    if (value is BigInt ||
        value is Numeric ||
        value is num ||
        value is String ||
        value is bool) {
      return value;
    }
    if (value is List) {
      return value.map(_canonicalizeValue).toList();
    }
    if (value is Map) {
      final canonical = <String, dynamic>{};
      final sortedKeys = value.keys.toList()
        ..sort((a, b) => a.toString().compareTo(b.toString()));
      for (final key in sortedKeys) {
        canonical[key.toString()] = _canonicalizeValue(value[key]);
      }
      return canonical;
    }
    return value;
  }

  void _validateParams(Map<String, dynamic> op, List<ParamX> params) {
    // Check for unknown parameters
    final validCodes = {for (final p in params) p.c};
    for (final key in op.keys) {
      if (!validCodes.contains(key)) {
        throw ArgumentError('Unknown parameter: $key');
      }
    }

    // Check required parameters (only input and both directions)
    for (final param in params) {
      if (param.req &&
          (param.direction == 'input' || param.direction == 'both') &&
          !op.containsKey(param.c)) {
        throw ArgumentError('Missing required parameter: ${param.c}');
      }
    }
  }

  void _validateRequestShape(QueryX query, dynamic data) {
    // GET operations should have empty data array
    if (query.isGet && (data is! List || data.isNotEmpty)) {
      throw ArgumentError('GET operations require an empty data list');
    }

    // SET single record operations
    if (query.isSet && query.isSingle) {
      if (data is! Map && (data is! List || data.length != 1)) {
        throw ArgumentError('Single SET operations require exactly one record');
      }
    }
  }
}
