part of 'db_context.dart';

extension _DbContextQueries on DbContext {
  Future<DataModel> _executeQuery(
    int queryId,
    Map<String, dynamic> op,
    dynamic data,
    bool cache,
  ) async {
    final query = queries.byId(queryId);
    if (query == null) {
      throw ArgumentError('Query not found: $queryId');
    }

    final queryParams = params.byQuery(queryId);
    _validateParams(op, queryParams);
    _validateRequestShape(query, data);

    final request = JxCodec.encodeRequest(op, data, queryParams);
    final cacheResult = cache && query.isGet && !query.isSingle;

    if (!query.isGet) {
      return _fetchModel(query, request, cacheResult, null);
    }

    // Build query key for caching and deduplication
    final projectionVersion = 0; // TODO: compute from query metadata
    final key = _QueryKey(queryId, projectionVersion, _canonicalizeArgs(op));

    final existing = _inflightRequests[key];
    if (existing != null) {
      _logCacheOperation(
        'FETCH_DEDUP',
        modelId: query.modelId,
        queryId: queryId,
      );
      return await existing as DataModel;
    }

    final future = _fetchModel(query, request, cacheResult, key);
    _inflightRequests[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflightRequests[key], future)) {
        _inflightRequests.remove(key);
      }
    }
  }

  Future<List<DataModel>> _executeComposedQuery(
    int queryId,
    Map<String, dynamic> op,
    dynamic data,
    bool cache,
  ) async {
    final query = queries.byId(queryId);
    if (query == null) {
      throw ArgumentError('Query not found: $queryId');
    }

    final queryParams = params.byQuery(queryId);
    _validateParams(op, queryParams);
    _validateRequestShape(query, data);

    final request = JxCodec.encodeRequest(op, data, queryParams);
    final cacheResult = cache && query.isGet;

    if (!query.isGet) {
      return _fetchComposedModel(query, request, cacheResult, null);
    }

    // Build query key for caching and deduplication
    final projectionVersion = 0; // TODO: compute from query metadata
    final key = _QueryKey(queryId, projectionVersion, _canonicalizeArgs(op));

    final existing = _inflightRequests[key];
    if (existing != null) {
      _logCacheOperation(
        'FETCH_DEDUP',
        modelId: query.modelId,
        queryId: queryId,
      );
      return await existing as List<DataModel>;
    }

    final future = _fetchComposedModel(query, request, cacheResult, key);
    _inflightRequests[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflightRequests[key], future)) {
        _inflightRequests.remove(key);
      }
    }
  }

  Future<DataModel> _fetchModel(
    QueryX query,
    Map<String, dynamic> request,
    bool cacheResult,
    _QueryKey? key,
  ) async {
    final scope = _scope;
    final requestGeneration = _generation++;
    final fetchRequestTime = DateTime.now().millisecondsSinceEpoch;
    final response = await _executeModel(query.i, request);
    _requireScope(scope);
    final result = _scopeModel(response, modelId: query.modelId);
    final fetchResponseTime = DateTime.now().millisecondsSinceEpoch;

    if (key != null && cacheResult) {
      return _cacheAndNotify(
        key,
        result,
        requestGeneration,
        fetchRequestTime,
        fetchResponseTime,
      );
    }
    return result;
  }

  Future<List<DataModel>> _fetchComposedModel(
    QueryX query,
    Map<String, dynamic> request,
    bool cacheResult,
    _QueryKey? key,
  ) async {
    final scope = _scope;
    final requestGeneration = _generation++;
    final fetchRequestTime = DateTime.now().millisecondsSinceEpoch;
    final response = await _executeComposedModel(query.i, request);
    _requireScope(scope);
    final result = List<DataModel>.unmodifiable(
      response.map((model) => _scopeModel(model)),
    );
    final fetchResponseTime = DateTime.now().millisecondsSinceEpoch;

    if (key != null && cacheResult) {
      return _cacheAndNotifyComposed(
        key,
        result,
        requestGeneration,
        fetchRequestTime,
        fetchResponseTime,
      );
    }
    return result;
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
    if (value is BigInt || value is Numeric || value is num || value is String || value is bool) {
      return value;
    }
    if (value is List) {
      return value.map(_canonicalizeValue).toList();
    }
    if (value is Map) {
      final canonical = <String, dynamic>{};
      final sortedKeys = value.keys.toList()..sort((a, b) => a.toString().compareTo(b.toString()));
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
    if (query.isGet && data is! List) {
      throw ArgumentError('GET operations require data to be a List');
    }

    // SET single record operations
    if (query.isSet && query.isSingle) {
      if (data is! Map && (data is! List || data.length != 1)) {
        throw ArgumentError('Single SET operations require exactly one record');
      }
    }
  }
}
