/// Session-scoped database context and model and schema registries.
library;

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

  QueryService? _queryService;
  Map<_QueryKey, _CachedResult> _cachedResults = {};
  Map<int, Map<String, _Binding>> _modelBindings = {};
  Map<_QueryKey, Future<dynamic>> _inflightRequests = {};
  int _revision = 0;
  int _generation = 0;
  Object _scope = Object();

  /// Replace the service and invalidate work from the previous service.
  void setQueryService(QueryService service) {
    if (identical(_queryService, service)) return;
    _queryService = service;
    _cachedResults.clear();
    _inflightRequests.clear();
    _scope = Object();
  }

  /// Fetch a record as a positional DataModel using the query for the model.
  ///
  /// Returns the record data as a positional `DataModel` with one row.
  Future<DataModel> fetchRecord({
    required int modelId,
    required dynamic recordId,
    int queryId = 5000,
  }) => _queryRecord(queryId, modelId, recordId);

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
  }) => _openForEdit(model, modelId, recordId, cachedSections, sectionFieldsPresent);

  /// Open an insert draft bound to this scope.
  RecordX openForCreate({required int modelId, int queryId = 5001}) =>
      _openForCreate(modelId);

  /// Save the draft using its record version and decode the returned record.
  ///
  /// A standalone draft becomes bound to the context on its first save. For an
  /// app-created draft, use [openForEdit] or [openForCreate] to bind it earlier.
  /// Returns the saved record as a positional DataModel.
  Future<DataModel> saveChanges(
    RecordX record, {
    int queryId = 5001,
  }) async =>
      _queryRecord(queryId, record.modelId, record.recordId, draft: record);

  /// Binds a UI instance to a model's cached results.
  ///
  /// The UI receives the current results immediately if available, then future
  /// updates. Call [unbindModel] when the UI is dismissed or released.
  void bindModel({
    required int modelId,
    required String uiId,
    required void Function(DataModel result, int revision) callback,
  }) => _bindModel(modelId, uiId, callback);

  /// Unbind a UI instance from a model.
  ///
  /// Idempotent - safe to call multiple times or when not bound.
  void unbindModel({required int modelId, required String uiId}) =>
      _unbindModel(modelId, uiId);

  /// Returns the cached query result for a model, if available.
  DataModel? getCachedModel(int modelId) => _getCachedModel(modelId);

  /// Find the designated list query for a model.
  ///
  /// Returns the QueryX with role='model_output' for the given model,
  /// or the first GET non-single query. Throws if not found.
  QueryX getModelListQuery(int modelId) {
    // First try to find one with role='model_output'
    for (final q in queries.all) {
      if (q.modelId == modelId && q.role == 'model_output') {
        return q;
      }
    }

    // Fall back to any GET non-single query
    for (final q in queries.all) {
      if (q.modelId == modelId && q.isGet && !q.isSingle) {
        return q;
      }
    }

    throw StateError('No list query found for model $modelId');
  }

  /// Fetches and caches the result of the designated list query.
  Future<DataModel> fetchModelList({
    required int modelId,
    Map<String, dynamic> filters = const {},
  }) => executeQuery(queryId: getModelListQuery(modelId).i, op: filters);

  /// Executes a QueryX operation and returns its result.
  ///
  /// Identical reads with the same cache policy use the pending request.
  /// When [cache] is true, collection reads update the model's cached results.
  Future<DataModel> executeQuery({
    required int queryId,
    Map<String, dynamic> op = const {},
    dynamic data = const [],
    bool cache = true,
  }) => _executeQuery(queryId, op, data, cache);

  /// Executes a composed QueryX operation and returns ordered List<DataModel>.
  ///
  /// A composed query returns multiple groups in registered order. Each group
  /// becomes one DataModel, including empty groups. The ordered list is cached
  /// atomically as a single snapshot.
  Future<List<DataModel>> executeComposedQuery({
    required int queryId,
    Map<String, dynamic> op = const {},
    dynamic data = const [],
    bool cache = true,
  }) => _executeComposedQuery(queryId, op, data, cache);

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
    _cachedResults = {};
    _modelBindings = {};
    _inflightRequests = {};
    _revision = 0;
    _scope = Object();
  }

  /// Clear metadata and invalidate outstanding requests, rows, and drafts.
  void clear() {
    final cachedModelCount = _cachedResults.length;
    final totalBindings = _modelBindings.values.fold(
      0,
      (sum, m) => sum + m.length,
    );
    final inflightCount = _inflightRequests.length;

    models.clear();
    types.clear();
    fields.clear();
    queries.clear();
    params.clear();
    _cachedResults = {};
    _modelBindings = {};
    _inflightRequests = {};
    _queryService = null;
    _scope = Object();

    _logCacheOperation(
      'CLEAR',
      reason:
          'cleared cachedModels=$cachedModelCount totalBindings=$totalBindings inflightRequests=$inflightCount',
    );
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
