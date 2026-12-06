part of 'db_context.dart';

extension _DbContextCache on DbContext {
  void _bindModel(
    int modelId,
    String uiId,
    void Function(List<DataModel> result, int revision) callback,
  ) {
    final bindings = _modelBindings.putIfAbsent(modelId, () => {});
    bindings[uiId] = (uiId: uiId, callback: callback);

    // Check for cached results
    final cached = _cachedModels[modelId];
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
        callback(cached.models, cached.revision);
        _logCacheOperation(
          'BIND_IMMEDIATE_DELIVERY',
          modelId: modelId,
          revision: cached.revision,
          queryId: cached.queryId,
          requestTime: cached.fetchRequestTime,
          responseTime: cached.fetchResponseTime,
          rowCount: cached.models.first.rows.length,
          reason: 'uiId="$uiId" delivered cached results',
        );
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

  List<DataModel>? _getCachedModels(int modelId) {
    final cached = _cachedModels[modelId];

    if (cached != null) {
      final age =
          DateTime.now().millisecondsSinceEpoch - cached.fetchResponseTime;
      _logCacheOperation(
        'CACHE_HIT',
        modelId: modelId,
        revision: cached.revision,
        queryId: cached.queryId,
        requestTime: cached.fetchRequestTime,
        responseTime: cached.fetchResponseTime,
        rowCount: cached.models.first.rows.length,
        reason: 'age=${age}ms',
      );
    } else {
      _logCacheOperation('CACHE_MISS', modelId: modelId);
    }

    return cached?.models;
  }

  List<DataModel> _cacheAndNotify(
    int modelId,
    int queryId,
    List<DataModel> result,
    int requestScope,
    int fetchRequestTime,
    int fetchResponseTime,
  ) {
    // Check if this is still the newest request for this model
    final cached = _cachedModels[modelId];
    if (cached != null && requestScope < cached.revision) {
      // An older request - don't update cache, but return the fetched results
      _logCacheOperation(
        'CACHE_SKIP_OLD',
        modelId: modelId,
        queryId: queryId,
        requestTime: fetchRequestTime,
        responseTime: fetchResponseTime,
        revision: requestScope,
        cachedRevision: cached.revision,
        reason:
            'Older request (rev $requestScope < cached rev ${cached.revision})',
      );
      return result;
    }

    // Update cache
    final revision = ++_revision;
    _cachedModels[modelId] = (
      models: result,
      revision: revision,
      fetchRequestTime: fetchRequestTime,
      fetchResponseTime: fetchResponseTime,
      queryId: queryId,
    );

    _logCacheOperation(
      'CACHE_UPDATE',
      modelId: modelId,
      queryId: queryId,
      requestTime: fetchRequestTime,
      responseTime: fetchResponseTime,
      revision: revision,
      rowCount: result.first.rows.length,
      previousRevision: cached?.revision,
    );

    // Notify bound UIs
    final bindingCount = _notifyBindings(modelId, result, revision);

    if (bindingCount > 0) {
      _logCacheOperation(
        'NOTIFY_BINDINGS',
        modelId: modelId,
        revision: revision,
        bindingCount: bindingCount,
      );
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

  int _notifyBindings(int modelId, List<DataModel> result, int revision) {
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

typedef _CachedModels = ({
  List<DataModel> models,
  int revision,
  int fetchRequestTime,
  int fetchResponseTime,
  int queryId,
});

typedef _Binding = ({
  String uiId,
  void Function(List<DataModel> result, int revision) callback,
});
