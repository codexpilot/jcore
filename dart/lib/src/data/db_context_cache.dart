part of 'db_context.dart';

class _QueryKey {
  final int queryId;
  final int projectionVersion;
  final Map<String, dynamic> args;

  _QueryKey(this.queryId, this.projectionVersion, this.args);

  @override
  bool operator ==(Object other) =>
      other is _QueryKey &&
      queryId == other.queryId &&
      projectionVersion == other.projectionVersion &&
      _deepEquals(args, other.args);

  @override
  int get hashCode =>
      Object.hash(queryId, projectionVersion, _deepEqualsHash(args));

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
      final sortedKeys = value.keys.toList()..sort((a, b) => a.toString().compareTo(b.toString()));
      return Object.hashAll(sortedKeys.map((k) => Object.hash(k, _deepEqualsHash(value[k]))));
    }
    return value.hashCode;
  }
}

typedef _CachedResult = ({
  dynamic result, // DataModel | List<DataModel>
  int revision,
  int generation,
  int fetchRequestTime,
  int fetchResponseTime,
  int queryId,
});

typedef _Binding = ({
  String uiId,
  void Function(DataModel result, int revision) callback,
});

extension _DbContextCache on DbContext {
  void _bindModel(
    int modelId,
    String uiId,
    void Function(DataModel result, int revision) callback,
  ) {
    final bindings = _modelBindings.putIfAbsent(modelId, () => {});
    bindings[uiId] = (uiId: uiId, callback: callback);

    // Check for cached results - find default query for this model
    final cached = _getCachedModelResult(modelId);
    final hasCache = cached != null;

    _logCacheOperation(
      'BIND',
      modelId: modelId,
      revision: cached?.revision,
      reason:
          'uiId="$uiId" totalBindings=${bindings.length} hasCache=$hasCache',
    );

    // Deliver current results if available
    if (cached != null) {
      try {
        final result = cached.result;
        if (result is DataModel) {
          callback(result, cached.revision);
          _logCacheOperation(
            'BIND_IMMEDIATE_DELIVERY',
            modelId: modelId,
            revision: cached.revision,
            queryId: cached.queryId,
            requestTime: cached.fetchRequestTime,
            responseTime: cached.fetchResponseTime,
            rowCount: result.data.length,
            reason: 'uiId="$uiId" delivered cached results',
          );
        }
      } catch (e) {
        _logCacheOperation(
          'BIND_IMMEDIATE_ERROR',
          modelId: modelId,
          revision: cached.revision,
          reason: 'uiId="$uiId" callback failed: $e',
        );
      }
    }
  }

  void _unbindModel(int modelId, String uiId) {
    final bindings = _modelBindings[modelId];
    final existed = bindings?.remove(uiId) != null;
    final remainingCount = bindings?.length ?? 0;

    _logCacheOperation(
      'UNBIND',
      modelId: modelId,
      reason: 'uiId="$uiId" existed=$existed remainingBindings=$remainingCount',
    );

    // Clean up empty binding maps
    if (remainingCount == 0) {
      _modelBindings.remove(modelId);
    }
  }

  DataModel? _getCachedModel(int modelId) {
    final cached = _getCachedModelResult(modelId);

    if (cached != null) {
      final age =
          DateTime.now().millisecondsSinceEpoch - cached.fetchResponseTime;
      final result = cached.result;
      _logCacheOperation(
        'CACHE_HIT',
        modelId: modelId,
        revision: cached.revision,
        queryId: cached.queryId,
        requestTime: cached.fetchRequestTime,
        responseTime: cached.fetchResponseTime,
        rowCount: result is DataModel ? result.data.length : 0,
        reason: 'age=${age}ms',
      );
      return result is DataModel ? result : null;
    } else {
      _logCacheOperation('CACHE_MISS', modelId: modelId);
    }

    return null;
  }

  _CachedResult? _getCachedModelResult(int modelId) {
    // Find the default query for this model and look up its cached result
    try {
      final query = getModelListQuery(modelId);
      final key = _QueryKey(query.i, 0, const {}); // TODO: projection version
      return _cachedResults[key];
    } catch (e) {
      return null;
    }
  }

  DataModel _cacheAndNotify(
    _QueryKey key,
    DataModel result,
    int requestScope,
    int fetchRequestTime,
    int fetchResponseTime,
  ) {
    // Check if this is still the newest request for this query key
    final cached = _cachedResults[key];
    if (cached != null && requestScope < cached.generation) {
      // An older request - don't update cache, but return the fetched results
      _logCacheOperation(
        'CACHE_SKIP_OLD',
        queryId: key.queryId,
        requestTime: fetchRequestTime,
        responseTime: fetchResponseTime,
        revision: requestScope,
        cachedRevision: cached.generation,
        reason:
            'Older request (gen $requestScope < cached gen ${cached.generation})',
      );
      return result;
    }

    // Update cache
    final revision = ++_revision;
    final generation = requestScope;
    _cachedResults[key] = (
      result: result,
      revision: revision,
      generation: generation,
      fetchRequestTime: fetchRequestTime,
      fetchResponseTime: fetchResponseTime,
      queryId: key.queryId,
    );

    _logCacheOperation(
      'CACHE_UPDATE',
      queryId: key.queryId,
      requestTime: fetchRequestTime,
      responseTime: fetchResponseTime,
      revision: revision,
      rowCount: result.data.length,
      previousRevision: cached?.revision,
    );

    // Notify bound UIs if this is a model query
    final query = queries.byId(key.queryId);
    if (query?.modelId != null) {
      final bindingCount = _notifyBindings(query!.modelId!, result, revision);
      if (bindingCount > 0) {
        _logCacheOperation(
          'NOTIFY_BINDINGS',
          modelId: query.modelId,
          revision: revision,
          bindingCount: bindingCount,
        );
      }
    }

    return result;
  }

  void _logCacheOperation(
    String operation, {
    int? modelId,
    int? queryId,
    int? requestTime,
    int? responseTime,
    int? duration,
    int? revision,
    int? cachedRevision,
    int? previousRevision,
    int? rowCount,
    int? bindingCount,
    String? reason,
  }) {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final parts = <String>['[$timestamp]', 'DbContext.$operation'];

    if (modelId != null) parts.add('model=$modelId');
    if (queryId != null) parts.add('query=$queryId');
    if (revision != null) parts.add('rev=$revision');
    if (cachedRevision != null) parts.add('cachedRev=$cachedRevision');
    if (previousRevision != null) parts.add('prevRev=$previousRevision');
    if (requestTime != null) parts.add('reqTime=$requestTime');
    if (responseTime != null) parts.add('respTime=$responseTime');
    if (duration != null) parts.add('duration=${duration}ms');
    if (rowCount != null) parts.add('rows=$rowCount');
    if (bindingCount != null) parts.add('bindings=$bindingCount');
    if (reason != null) parts.add('reason="$reason"');

    print(parts.join(' '));
  }

  List<DataModel> _cacheAndNotifyComposed(
    _QueryKey key,
    List<DataModel> result,
    int requestScope,
    int fetchRequestTime,
    int fetchResponseTime,
  ) {
    // Check if this is still the newest request for this query key
    final cached = _cachedResults[key];
    if (cached != null && requestScope < cached.generation) {
      // An older request - don't update cache, but return the fetched results
      _logCacheOperation(
        'CACHE_SKIP_OLD',
        queryId: key.queryId,
        requestTime: fetchRequestTime,
        responseTime: fetchResponseTime,
        revision: requestScope,
        cachedRevision: cached.generation,
        reason:
            'Older request (gen $requestScope < cached gen ${cached.generation})',
      );
      return result;
    }

    // Update cache with composed result
    final revision = ++_revision;
    final generation = requestScope;
    _cachedResults[key] = (
      result: result,
      revision: revision,
      generation: generation,
      fetchRequestTime: fetchRequestTime,
      fetchResponseTime: fetchResponseTime,
      queryId: key.queryId,
    );

    final totalRows = result.fold<int>(0, (sum, model) => sum + model.data.length);
    _logCacheOperation(
      'CACHE_UPDATE_COMPOSED',
      queryId: key.queryId,
      requestTime: fetchRequestTime,
      responseTime: fetchResponseTime,
      revision: revision,
      rowCount: totalRows,
      previousRevision: cached?.revision,
      reason: 'Stored ${result.length} groups atomically',
    );

    // Notify bound UIs if the main group (index 0) has a model
    final query = queries.byId(key.queryId);
    if (query?.modelId != null && result.isNotEmpty) {
      final mainGroup = result.first;
      final bindingCount = _notifyBindings(query!.modelId!, mainGroup, revision);
      if (bindingCount > 0) {
        _logCacheOperation(
          'NOTIFY_BINDINGS',
          modelId: query.modelId,
          revision: revision,
          bindingCount: bindingCount,
        );
      }
    }

    return result;
  }

  int _notifyBindings(int modelId, DataModel result, int revision) {
    final bindings = _modelBindings[modelId];
    if (bindings == null) return 0;

    var notifiedCount = 0;
    for (final binding in bindings.values) {
      try {
        binding.callback(result, revision);
        notifiedCount++;
      } catch (e) {
        // Log but don't throw - one binding failure shouldn't break others
        _logCacheOperation(
          'NOTIFY_ERROR',
          modelId: modelId,
          revision: revision,
          reason: 'Binding ${binding.uiId} failed: $e',
        );
      }
    }
    return notifiedCount;
  }
}
