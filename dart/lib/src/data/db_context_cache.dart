part of 'db_context.dart';

/// The output model and cache effects of a registered QueryX operation.
final class ModelQueryBinding {
  ModelQueryBinding({
    required this.queryId,
    required this.modelId,
    this.refreshesCache = false,
    this.completeCollection = false,
    List<int> composedGroupIds = const [],
    Set<int> invalidatesModelIds = const {},
  }) : composedGroupIds = List.unmodifiable(composedGroupIds),
       invalidatesModelIds = Set.unmodifiable(invalidatesModelIds) {
    if (queryId <= 0 || modelId <= 0) {
      throw ArgumentError('Query and model IDs must be positive.');
    }
    if (this.composedGroupIds.isNotEmpty &&
        (this.composedGroupIds.length < 2 ||
            this.composedGroupIds.first != modelId ||
            this.composedGroupIds.any((id) => id <= 0))) {
      throw ArgumentError('Composed groups must start with the root model.');
    }
    if (this.invalidatesModelIds.any((id) => id <= 0) ||
        (refreshesCache && this.invalidatesModelIds.isNotEmpty)) {
      throw ArgumentError('A refresh cannot also invalidate model caches.');
    }
  }

  final int queryId;
  final int modelId;
  final bool refreshesCache;

  /// The scoped query service exhausts all pages before publication.
  final bool completeCollection;
  final List<int> composedGroupIds;
  final Set<int> invalidatesModelIds;
}

/// One publication of a root ModelX result and, when composed, its child groups.
final class ModelCacheSnapshot {
  const ModelCacheSnapshot._(this._result, this.revision, this.isStale);

  final Object _result;

  /// Local publication revision, independent of row and schema versions.
  final int revision;

  /// Whether a write invalidated this snapshot since it was published.
  final bool isStale;

  DataModel get root {
    final result = _result;
    return result is DataModel ? result : (result as List<DataModel>).first;
  }

  /// All groups in projection order, including the root and any empty groups.
  List<DataModel> get groups {
    final result = _result;
    return result is DataModel
        ? List.unmodifiable([result])
        : result as List<DataModel>;
  }
}

/// Identifies one named data source in a mounted UX instance.
typedef ModelCacheConsumer = ({
  String uxId,
  String instanceId,
  String dataSource,
});

/// Close from the owning view model or widget's dispose method.
final class ModelCacheSubscription {
  ModelCacheSubscription._(void Function() onClose) : _onClose = onClose;

  void Function()? _onClose;

  void close() {
    final close = _onClose;
    _onClose = null;
    close?.call();
  }
}

class _ModelCacheEntry {
  final subscribers =
      <
        Object,
        ({
          ModelCacheConsumer consumer,
          void Function(ModelCacheSnapshot?) onChanged,
        })
      >{};
  ModelCacheSnapshot? snapshot;
  Future<ModelCacheSnapshot>? pending;
  int generation = 0;
}

extension _DbContextCache on DbContext {
  void _registerModelQueries(Iterable<ModelQueryBinding> bindings) {
    final byQuery = Map.of(_modelQueries);
    final refreshes = Map.of(_modelRefreshQueries);
    for (final binding in bindings) {
      if (byQuery.containsKey(binding.queryId)) {
        throw ArgumentError(
          'Query ${binding.queryId} already has a model binding.',
        );
      }
      final query = queries.byId(binding.queryId);
      if (query != null &&
          binding.refreshesCache &&
          !_isCollectionQuery(query)) {
        throw ArgumentError('Query ${query.i} is not a collection read.');
      }
      byQuery[binding.queryId] = binding;
      if (binding.refreshesCache) {
        if (refreshes.containsKey(binding.modelId)) {
          throw ArgumentError(
            'Model ${binding.modelId} already has a refresh query.',
          );
        }
        refreshes[binding.modelId] = binding;
      }
    }
    _modelQueries = byQuery;
    _modelRefreshQueries = refreshes;
  }

  ModelQueryBinding? _modelQuery(int queryId) {
    final explicit = _modelQueries[queryId];
    if (explicit != null) return explicit;
    final query = queries.byId(queryId);
    if (query == null || query.targetKind != 'model' || query.modelId == null) {
      return null;
    }
    final modelId = query.modelId!;
    return ModelQueryBinding(
      queryId: queryId,
      modelId: modelId,
      refreshesCache: _collectionQuery(modelId)?.i == queryId,
      invalidatesModelIds: query.isSet ? {modelId} : const {},
    );
  }

  QueryX? _collectionQuery(int modelId) {
    final explicit = _modelRefreshQueries[modelId];
    if (explicit != null) return queries.byId(explicit.queryId);
    QueryX? first;
    for (final query in queries.all) {
      if (query.targetKind != 'model' ||
          query.modelId != modelId ||
          _modelQueries.containsKey(query.i) ||
          !_isCollectionQuery(query)) {
        continue;
      }
      if (query.role == 'model_output') return query;
      first ??= query;
    }
    return first;
  }

  bool _isCollectionQuery(QueryX query) =>
      query.isGet && !query.isSingle && !query.isPaged && !query.requiresId;

  ModelCacheSubscription _subscribeModel(
    int modelId,
    ModelCacheConsumer consumer,
    void Function(ModelCacheSnapshot?) onChanged,
  ) {
    final entry = _modelCache.putIfAbsent(modelId, _ModelCacheEntry.new);
    final token = Object();
    entry.subscribers[token] = (consumer: consumer, onChanged: onChanged);
    if (entry.snapshot != null) _notifySubscriber(onChanged, entry.snapshot);

    return ModelCacheSubscription._(() {
      entry.subscribers.remove(token);
      if (entry.subscribers.isEmpty && identical(_modelCache[modelId], entry)) {
        _modelCache.remove(modelId);
        entry.snapshot = null;
        entry.pending = null;
      }
    });
  }

  void _bindModel(
    int modelId,
    String uiId,
    void Function(DataModel, int) callback,
  ) {
    final key = (modelId, uiId);
    final previous = _legacyBindings[key];
    _legacyBindings[key] = subscribeModel(
      modelId: modelId,
      uxId: uiId,
      instanceId: uiId,
      dataSource: 'model',
      onChanged: (snapshot) {
        if (snapshot != null && !snapshot.isStale) {
          callback(snapshot.root, snapshot.revision);
        }
      },
    );
    previous?.close();
  }

  Future<ModelCacheSnapshot> _refreshModel(int modelId) async {
    final binding = _modelRefreshQueries[modelId];
    if (binding == null) {
      final query = getModelListQuery(modelId);
      final request = _encodeQuery(query, const {}, const []);
      return _refreshSnapshot(
        modelQuery(query.i)!,
        () => _executeModel(query.i, request),
      );
    }
    return _refreshSnapshot(binding, () async {
      if (binding.composedGroupIds.isEmpty) {
        return _executeModel(binding.queryId, {});
      }
      return List<DataModel>.unmodifiable(
        await _executeComposedModel(binding.queryId, {}),
      );
    });
  }

  Future<ModelCacheSnapshot> _refreshSnapshot(
    ModelQueryBinding binding,
    Future<Object> Function() fetch,
  ) {
    final entry = _modelCache[binding.modelId];
    final pending = entry?.pending;
    if (pending != null) return pending;
    final scope = _scope;
    final generation = entry?.generation;

    final future = () async {
      final Object result;
      try {
        result = await fetch();
      } on QueryFailure catch (error) {
        // A denied collection revokes the last authorized snapshot for every
        // subscriber. A late denial cannot retire a newer scope or write.
        if (error.accessDenied &&
            entry != null &&
            entry.snapshot != null &&
            identical(_scope, scope) &&
            identical(_modelCache[binding.modelId], entry) &&
            entry.generation == generation) {
          entry.snapshot = null;
          _inflightRequests.removeWhere(
            (key, _) => key.queryId == binding.queryId,
          );
          _notifySubscribers(entry);
        }
        rethrow;
      }
      _requireScope(scope);
      final groups = result is DataModel ? [result] : result as List<DataModel>;
      final expected = binding.composedGroupIds.isEmpty
          ? [binding.modelId]
          : binding.composedGroupIds;
      if (groups.length != expected.length ||
          Iterable<int>.generate(groups.length).any(
            (index) =>
                !groups[index].isSuccess ||
                groups[index].modelId != expected[index],
          )) {
        throw FormatException(
          'Query ${binding.queryId} returned an invalid model projection.',
        );
      }
      if (entry == null) return ModelCacheSnapshot._(result, 0, false);
      if (!identical(_modelCache[binding.modelId], entry) ||
          entry.generation != generation) {
        throw StateError('The model refresh is no longer current.');
      }

      final snapshot = ModelCacheSnapshot._(result, ++_revision, false);
      entry.snapshot = snapshot;
      // Verification of a new publication must not join a point read
      // started against a previous one.
      _inflightRequests.removeWhere((key, _) => key.queryId == binding.queryId);
      _notifySubscribers(entry);
      return snapshot;
    }();
    if (entry == null) return future;
    entry.pending = future;
    return future.whenComplete(() {
      if (identical(entry.pending, future)) entry.pending = null;
    });
  }

  void _markQueryWritten(int queryId) {
    final affected = modelQuery(queryId)?.invalidatesModelIds ?? const <int>{};
    if (affected.isEmpty) return;
    // A post-write Related read must never join a pre-write request. Those
    // requests may include composed groups outside the root model binding.
    _inflightRequests.clear();
    final entries = Map.of(_modelCache);
    for (final MapEntry(key: modelId, value: entry) in entries.entries) {
      if (!identical(_modelCache[modelId], entry)) continue;
      final groups =
          _modelRefreshQueries[modelId]?.composedGroupIds ?? const <int>[];
      if (!affected.contains(modelId) && !groups.any(affected.contains)) {
        continue;
      }
      entry.generation++;
      entry.pending = null;
      final snapshot = entry.snapshot;
      if (snapshot == null || snapshot.isStale) continue;
      entry.snapshot = ModelCacheSnapshot._(
        snapshot._result,
        snapshot.revision,
        true,
      );
      _notifySubscribers(entry);
    }
  }

  void _resetModelCache({required bool retainSubscribers}) {
    final entries = List.of(_modelCache.values);
    if (!retainSubscribers) {
      _modelCache.clear();
      _legacyBindings.clear();
    }
    for (final entry in entries) {
      entry.generation++;
      entry.pending = null;
      entry.snapshot = null;
      _notifySubscribers(entry);
      if (!retainSubscribers) entry.subscribers.clear();
    }
  }

  void _notifySubscribers(_ModelCacheEntry entry) {
    final snapshot = entry.snapshot;
    for (final token in List.of(entry.subscribers.keys)) {
      if (!identical(entry.snapshot, snapshot)) return;
      final subscriber = entry.subscribers[token];
      if (subscriber != null) _notifySubscriber(subscriber.onChanged, snapshot);
    }
  }

  void _notifySubscriber(
    void Function(ModelCacheSnapshot?) onChanged,
    ModelCacheSnapshot? snapshot,
  ) {
    try {
      onChanged(snapshot);
    } catch (error, stack) {
      // A consumer cannot prevent delivery to the other subscribers.
      developer.log(
        'Model cache subscriber failed',
        error: error,
        stackTrace: stack,
      );
    }
  }
}
