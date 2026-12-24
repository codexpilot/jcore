/// Session-scoped database context and model and schema registries.
library;

import 'dart:developer' as developer;

import 'package:jcore/models.dart';

import '../codec/jx_codec.dart';
import '../data/numeric.dart';
import '../model/data_model.dart';
import '../registry/model_registry.dart';
import '../registry/typex_registry.dart';
import 'query_service.dart';
import 'record_x.dart';

part 'db_context_cache.dart';
part 'db_context_metadata.dart';
part 'db_context_queries.dart';
part 'db_context_records.dart';

enum RelationshipPolicy { cacheFirst, serverFirst }

/// Coordinates metadata, query results, and drafts for one session.
///
/// Create a context for each session and inject it into its consumers. The
/// [instance] singleton remains available for apps with one active session.
class DbContext {
  DbContext({this._queryService});

  static final DbContext instance = DbContext();

  final ModelRegistry models = ModelRegistry();
  final TypeXRegistry types = TypeXRegistry();
  final FieldXRegistry fields = FieldXRegistry();
  final QueryRegistry queries = QueryRegistry();
  final ParamRegistry params = ParamRegistry();

  IQueryService? _queryService;
  final _modelCache = <int, _ModelCacheEntry>{};
  final _legacyBindings = <(int, String), ModelCacheSubscription>{};
  Map<int, ModelQueryBinding> _modelQueries = {};
  Map<int, ModelQueryBinding> _modelRefreshQueries = {};
  final _inflightRequests = <_ReadRequest, Future<Object>>{};
  int _revision = 0;
  Object _scope = Object();

  /// Replace the service and invalidate work from the previous service.
  void setQueryService(IQueryService service) {
    if (identical(_queryService, service)) return;
    _queryService = service;
    _inflightRequests.clear();
    _scope = Object();
    _resetModelCache(retainSubscribers: true);
  }

  /// Fetch a record as a positional DataModel using the query for the model.
  ///
  /// Returns the record data as a positional `DataModel` with one row.
  Future<DataModel> fetchRecord({
    required int modelId,
    required dynamic recordId,
    int? queryId,
  }) => _queryRecord(
    queryId ?? _modelRefreshQueries[modelId]?.queryId ?? 5000,
    modelId,
    recordId,
  );

  /// Open a positional DataModel for editing in this scope.
  ///
  /// A model returned by this context carries its record identity and version.
  /// Child sections are provided as positional DataModels keyed by section name.
  RecordX openForEdit(
    DataModel model, {
    required int modelId,
    dynamic recordId,
    Map<String, DataModel> cachedSections = const {},
    Map<String, List<Set<String>>> sectionFieldsPresent = const {},
  }) => _openForEdit(
    model,
    modelId,
    recordId,
    cachedSections,
    sectionFieldsPresent,
  );

  /// Open an insert draft bound to this scope.
  RecordX openForCreate({required int modelId, int queryId = 5001}) =>
      _openForCreate(modelId);

  /// Save the draft using its record version and decode the returned record.
  ///
  /// A standalone draft becomes bound to the context on its first save. For an
  /// app-created draft, use [openForEdit] or [openForCreate] to bind it earlier.
  /// Returns the saved record as a positional DataModel.
  Future<DataModel> saveChanges(RecordX record, {int queryId = 5001}) async =>
      _queryRecord(queryId, record.modelId, record.recordId, draft: record);

  /// Registers QueryX outputs and cache roles from the session's projections.
  void registerModelQueries(Iterable<ModelQueryBinding> bindings) =>
      _registerModelQueries(bindings);

  /// Returns the explicitly registered or catalog-defined output of a QueryX.
  ModelQueryBinding? modelQuery(int queryId) => _modelQuery(queryId);

  /// Attaches one UX data source to a shared model snapshot.
  ///
  /// A new consumer receives an existing snapshot immediately. Closing the last
  /// subscription releases the snapshot and any pending refresh.
  ModelCacheSubscription subscribeModel({
    required int modelId,
    required String uxId,
    required String instanceId,
    required String dataSource,
    required void Function(ModelCacheSnapshot? snapshot) onChanged,
  }) => _subscribeModel(modelId, (
    uxId: uxId,
    instanceId: instanceId,
    dataSource: dataSource,
  ), onChanged);

  /// Returns the currently attached UX data sources for this model.
  List<ModelCacheConsumer> modelConsumers(int modelId) => List.unmodifiable(
    _modelCache[modelId]?.subscribers.values.map((entry) => entry.consumer) ??
        const <ModelCacheConsumer>[],
  );

  /// Returns the cached snapshot, including any composed result groups.
  ModelCacheSnapshot? getModelSnapshot(int modelId) =>
      _modelCache[modelId]?.snapshot;

  /// Refreshes the designated result for the model. Registered refreshes pass
  /// flat operation arguments to the session's query service.
  Future<ModelCacheSnapshot> refreshModel(int modelId) =>
      _refreshModel(modelId);

  /// Invalidates affected snapshots after an adapter completes a write.
  void markQueryWritten(int queryId) => _markQueryWritten(queryId);

  /// Attaches an existing single-table UI consumer to this model.
  void bindModel({
    required int modelId,
    required String uiId,
    required void Function(DataModel result, int revision) callback,
  }) => _bindModel(modelId, uiId, callback);

  /// Releases a consumer attached via [bindModel].
  void unbindModel({required int modelId, required String uiId}) =>
      _legacyBindings.remove((modelId, uiId))?.close();

  /// Returns the root table of the currently cached result, when present.
  DataModel? getCachedModel(int modelId) => getModelSnapshot(modelId)?.root;

  /// Finds the designated collection query in the QueryX catalog.
  QueryX getModelListQuery(int modelId) =>
      _collectionQuery(modelId) ??
      (throw StateError('No list query found for model $modelId'));

  /// A dependent read never publishes a filtered list as a model snapshot.
  /// Only a registered, complete collection with matching authorization and
  /// projection may answer it locally. The host supplies the relationship.
  Future<DataModel> readRelated({
    required int queryId,
    required int modelId,
    required String field,
    required Object parentId,
    required bool Function() authorized,
    required bool Function(DataModel) compatible,
    RelationshipPolicy policy = RelationshipPolicy.cacheFirst,
  }) async {
    final binding = modelQuery(queryId);
    final scope = _scope;
    void check() {
      _requireScope(scope);
      if (!authorized() ||
          binding == null ||
          binding.modelId != modelId ||
          binding.invalidatesModelIds.isNotEmpty ||
          binding.composedGroupIds.isNotEmpty) {
        throw StateError('Relationship is unavailable in this scope.');
      }
    }

    check();
    bool matches(Object? value) =>
        value == parentId ||
        (value is int || value is BigInt) &&
            (parentId is int || parentId is BigInt) &&
            value.toString() == parentId.toString();
    final snap = getModelSnapshot(modelId);
    if (policy == RelationshipPolicy.cacheFirst &&
        binding!.refreshesCache &&
        binding.completeCollection &&
        snap != null &&
        !snap.isStale &&
        snap.root.isSuccess &&
        snap.root.pagination == null &&
        compatible(snap.root)) {
      final column = snap.root.columnIndexByCode(field);
      if (column >= 0) {
        return DataModel(
          meta: snap.root.meta,
          data: snap.root.data.where((r) => matches(r[column])).toList(),
        );
      }
    }
    final rows = await executeQuery(
      queryId: queryId,
      op: {field: parentId},
      cache: false,
    );
    check();
    final column = rows.columnIndexByCode(field);
    if (!rows.isSuccess ||
        rows.modelId != modelId ||
        column < 0 ||
        rows.data.any((r) => !matches(r[column]))) {
      throw const FormatException('Invalid dependent collection.');
    }
    return rows;
  }

  /// Fetches and caches the result of the designated list query.
  Future<DataModel> fetchModelList({
    required int modelId,
    Map<String, dynamic> filters = const {},
  }) => executeQuery(
    queryId:
        _modelRefreshQueries[modelId]?.queryId ?? getModelListQuery(modelId).i,
    op: filters,
  );

  /// Executes a QueryX operation and returns its result.
  ///
  /// Only an unfiltered designated collection read can publish to the cache.
  /// Other reads use their own results without replacing the model snapshot.
  Future<DataModel> executeQuery({
    required int queryId,
    Map<String, dynamic> op = const {},
    dynamic data = const [],
    bool cache = true,
  }) => _executeQuery(queryId, op, data, cache);

  /// Executes a composed QueryX operation and returns an ordered `List<DataModel>`.
  ///
  /// A composed query returns multiple groups in registered order. Each group
  /// becomes one DataModel, including empty groups. A designated refresh can
  /// publish the ordered list atomically as one model snapshot.
  Future<List<DataModel>> executeComposedQuery({
    required int queryId,
    Map<String, dynamic> op = const {},
    dynamic data = const [],
    bool cache = true,
  }) => _executeComposedQuery(queryId, op, data, cache);

  /// Reads one page and returns its model and pagination together.
  ///
  /// The operation must be registered as a paged GET. Pages are request scoped
  /// and leave the shared collection snapshot untouched.
  Future<PagedQueryResult> executePagedQuery({
    required int queryId,
    Map<String, dynamic> op = const {},
  }) => _executePagedQuery(queryId, op);

  /// Replace the registries and invalidate rows and drafts from prior metadata.
  ///
  /// Model codes and IDs must be unique. Display names may repeat; lookup by
  /// an ambiguous name throws.
  /// Query and parameter definitions are validated and registered.
  void activate({
    required List<ModelX> models,
    required List<TypeX> types,
    required List<FieldX> fields,
    List<QueryX> queries = const [],
    List<ParamX> params = const [],
  }) {
    _activateMetadata(models, types, fields, queries, params);
    _modelQueries.clear();
    _modelRefreshQueries.clear();
    _inflightRequests.clear();
    _revision = 0;
    _scope = Object();
    _resetModelCache(retainSubscribers: false);
  }

  /// Clear metadata and invalidate outstanding requests, rows, and drafts.
  void clear() {
    models.clear();
    types.clear();
    fields.clear();
    queries.clear();
    params.clear();
    _modelQueries.clear();
    _modelRefreshQueries.clear();
    _inflightRequests.clear();
    _queryService = null;
    _scope = Object();
    _resetModelCache(retainSubscribers: false);
  }

  Future<DataModel> _executeModel(
    int queryId,
    Map<String, dynamic> request,
  ) async {
    final service = _queryService;
    if (service == null) {
      throw StateError('No query service set. Call setQueryService() first.');
    }
    return service.executeQuery(queryId, request);
  }

  Future<List<DataModel>> _executeComposedModel(
    int queryId,
    Map<String, dynamic> request,
  ) async {
    final service = _queryService;
    if (service == null) {
      throw StateError('No query service set. Call setQueryService() first.');
    }
    return service.executeComposedQuery(queryId, request);
  }

  void _requireScope(Object scope) {
    if (!identical(scope, _scope)) {
      throw StateError('The database session or metadata has changed.');
    }
  }
}
