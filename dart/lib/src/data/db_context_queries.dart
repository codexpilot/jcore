part of 'db_context.dart';

extension _DbContextQueries on DbContext {
  Future<dynamic> _executeQuery(
    int queryId,
    Map<String, dynamic> op,
    dynamic data,
    bool cache,
  ) async {
    // Validate early - before deduplication check
    final query = queries.byId(queryId);
    if (query == null) {
      throw ArgumentError('Query not found: $queryId');
    }

    final queryParams = params.byQuery(queryId);
    _validateParams(op, queryParams);
    _validateRequestShape(query, data);

    // Generate unique key for this request
    final requestKey = _makeRequestKey(queryId, op, data);

    // Check if this exact request is already in-flight
    final existing = _inflightRequests[requestKey];
    if (existing != null) {
      _logCacheOperation(
        'FETCH_DEDUP',
        modelId: query.modelId,
        queryId: queryId,
        reason: 'Request already in-flight',
      );
      return existing;
    }

    // Start new request and track it
    final future = _executeQueryImpl(
      queryId,
      query,
      op,
      data,
      cache,
      queryParams,
    );
    _inflightRequests[requestKey] = future;

    // Clean up when complete (success or failure)
    future.whenComplete(() {
      _inflightRequests.remove(requestKey);
    });

    return future;
  }

  /// Internal implementation of query execution.
  Future<dynamic> _executeQueryImpl(
    int queryId,
    QueryX query,
    Map<String, dynamic> op,
    dynamic data,
    bool cache,
    List<ParamX> queryParams,
  ) async {
    final fetchRequestTime = DateTime.now().millisecondsSinceEpoch;

    // Build and encode request
    final request = JxCodec.encodeRequest(op, data, queryParams);

    final scope = _scope;
    final requestScope = _revision;

    // For flat table queries, try to use JxQueryService for proper JxTable decoding
    if (query.modelId != null && cache) {
      final service = _queryService;
      if (service is JxQueryService) {
        _logCacheOperation(
          'FETCH_START',
          modelId: query.modelId,
          queryId: queryId,
          requestTime: fetchRequestTime,
          revision: requestScope,
        );

        final response = await service.executeJxQuery(queryId, request);
        final fetchResponseTime = DateTime.now().millisecondsSinceEpoch;

        _requireScope(scope);

        final meta = _schemaByModelId(query.modelId!);
        if (meta == null) {
          throw StateError('No schema available for model ${query.modelId}');
        }

        final table = JxTable.fromJson(body: response.body, meta: meta);

        _logCacheOperation(
          'FETCH_COMPLETE',
          modelId: query.modelId,
          queryId: queryId,
          requestTime: fetchRequestTime,
          responseTime: fetchResponseTime,
          duration: fetchResponseTime - fetchRequestTime,
          rowCount: table.rowCount(0),
          revision: requestScope,
        );

        return _cacheAndNotify(
          query.modelId!,
          queryId,
          table,
          scope,
          requestScope,
          fetchRequestTime,
          fetchResponseTime,
        );
      }
    }

    // Fall back to regular QueryService
    final service = _requireService<QueryService>(
      'Executing queries requires a QueryService.',
    );
    final result = await service.executeQuery(queryId, request);
    final fetchResponseTime = DateTime.now().millisecondsSinceEpoch;

    _requireScope(scope);

    if (query.modelId != null) {
      _logCacheOperation(
        'FETCH_NO_CACHE',
        modelId: query.modelId,
        queryId: queryId,
        requestTime: fetchRequestTime,
        responseTime: fetchResponseTime,
        duration: fetchResponseTime - fetchRequestTime,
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
