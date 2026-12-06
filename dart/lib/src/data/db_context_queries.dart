part of 'db_context.dart';

extension _DbContextQueries on DbContext {
  Future<List<DataModel>> _executeQuery(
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
    if (!query.isGet) return _fetchModels(query, request, cacheResult);

    final requestKey = '$cacheResult:${_makeRequestKey(queryId, op, data)}';
    final existing = _inflightRequests[requestKey];
    if (existing != null) {
      _logCacheOperation(
        'FETCH_DEDUP',
        modelId: query.modelId,
        queryId: queryId,
      );
      return existing;
    }

    final future = _fetchModels(query, request, cacheResult);
    _inflightRequests[requestKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflightRequests[requestKey], future)) {
        _inflightRequests.remove(requestKey);
      }
    }
  }

  Future<List<DataModel>> _fetchModels(
    QueryX query,
    Map<String, dynamic> request,
    bool cacheResult,
  ) async {
    final scope = _scope;
    final requestScope = _revision;
    final fetchRequestTime = DateTime.now().millisecondsSinceEpoch;
    final modelId = query.modelId;
    final result = await _executeModels(query.i, request);
    _requireScope(scope);
    final fetchResponseTime = DateTime.now().millisecondsSinceEpoch;

    if (modelId != null && cacheResult) {
      return _cacheAndNotify(
        modelId,
        query.i,
        result,
        requestScope,
        fetchRequestTime,
        fetchResponseTime,
      );
    }
    return result;
  }

  /// Generate a unique key for request deduplication.
  String _makeRequestKey(int queryId, Map<String, dynamic> op, dynamic data) {
    // Sort op keys for deterministic key generation
    final sortedKeys = op.keys.toList()..sort();
    final opStr = sortedKeys.map((k) => '$k=${op[k]}').join(',');
    final dataStr = data.toString();
    return '$queryId:$opStr:$dataStr';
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
