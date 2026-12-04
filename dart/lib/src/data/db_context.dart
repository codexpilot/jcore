/// Session-scoped database context and model and schema registries.
library;

import 'package:jcore/metax.dart';

import '../codec/jx_codec.dart';
import '../model/jx_table.dart';
import '../model/meta.dart';
import '../registry/model_registry.dart';
import '../registry/typex_registry.dart';
import '../registry/fieldx_registry.dart';
import '../registry/query_registry.dart';
import '../registry/param_registry.dart';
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

  QueryTransport? _queryService;
  Map<int, _CachedTable> _modelTables = {};
  Map<int, Map<String, _Binding>> _modelBindings = {};
  Map<String, Future<dynamic>> _inflightRequests = {};
  int _revision = 0;
  Object _scope = Object();

  /// Replace the service and invalidate work from the previous service.
  void setQueryService(QueryTransport service) {
    if (identical(_queryService, service)) return;
    _queryService = service;
    _scope = Object();
  }

  /// Fetch a grouped JX result with metadata.
  ///
  /// Pass the [meta] with model and field schemas. The caller holds the
  /// returned table for as long as it needs the result.
  Future<JxTable> fetchTable({
    required int queryId,
    required Meta meta,
    Map<String, dynamic> params = const {},
  }) async {
    final service = _requireService<JxQueryService>(
      'Fetching a JX table requires a JxQueryService.',
    );
    final scope = _scope;
    final response = await service.executeJxQuery(queryId, params);
    _requireScope(scope);
    return JxTable.fromJson(body: response.body, meta: meta);
  }

  /// Fetch a record as a map using the query for the model.
  ///
  /// Returns the record data as `Map<String, dynamic>`.
  Future<Map<String, dynamic>> fetchRecord({
    required int modelId,
    required dynamic recordId,
    int queryId = 5000,
  }) => _queryRecord(queryId, modelId, recordId);

  /// Open a row for editing in this scope.
  ///
  /// A row returned by this context carries its record identity and version.
  RecordX openForEdit(
    Map<String, dynamic> row, {
    required int modelId,
    dynamic recordId,
    Map<String, List<Map<String, dynamic>>> cachedSections = const {},
  }) => _openForEdit(row, modelId, recordId, cachedSections);

  /// Open an insert draft bound to this scope.
  RecordX openForCreate({required int modelId, int queryId = 5001}) =>
      _openForCreate(modelId);

  /// Save the draft using its record version and decode the returned record.
  ///
  /// A standalone draft becomes bound to the context on its first save. For an
  /// app-created draft, use [openForEdit] or [openForCreate] to bind it earlier.
  Future<Map<String, dynamic>> saveChanges(
    RecordX record, {
    int queryId = 5001,
  }) async =>
      _queryRecord(queryId, record.modelId, record.recordId, draft: record);

  /// Bind a UI instance to a model's cached table.
  ///
  /// The UI receives the current table immediately if available, then future
  /// updates. Call [unbindModel] when the UI is dismissed or released.
  void bindModel({
    required int modelId,
    required String uiId,
    required void Function(JxTable table, int revision) callback,
  }) => _bindModel(modelId, uiId, callback);

  /// Unbind a UI instance from a model.
  ///
  /// Idempotent - safe to call multiple times or when not bound.
  void unbindModel({required int modelId, required String uiId}) =>
      _unbindModel(modelId, uiId);

  /// Get the cached table for a model, if available.
  JxTable? getCachedTable(int modelId) => _getCachedTable(modelId);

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

  /// Fetch and cache the list for a model using its designated query.
  Future<JxTable> fetchModelList({
    required int modelId,
    Map<String, dynamic> filters = const {},
  }) async {
    final listQuery = getModelListQuery(modelId);
    final result = await executeQuery(
      queryId: listQuery.i,
      op: filters,
      data: const [],
      cache: true,
    );
    return result as JxTable;
  }

  /// Execute a QueryX operation with validation and caching.
  ///
  /// Prevents duplicate requests - if the same query with the same parameters
  /// is already in-flight, returns the existing Future instead of starting
  /// a new network request.
  ///
  /// Builds request from [op] (parameter code/value pairs) and [data] (record data).
  /// Validates parameters using the query's declared ParamX definitions.
  /// Returns the decoded result, caching it if appropriate for collection queries.
  /// Logs request/response timing and cache operations.
  Future<dynamic> executeQuery({
    required int queryId,
    Map<String, dynamic> op = const {},
    dynamic data = const [],
    bool cache = true,
  }) => _executeQuery(queryId, op, data, cache);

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
    _modelTables = {};
    _modelBindings = {};
    _revision = 0;
    _scope = Object();
  }

  /// Clear metadata and invalidate outstanding requests, rows, and drafts.
  void clear() {
    final cachedModelCount = _modelTables.length;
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
    _modelTables = {};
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

  T _requireService<T extends QueryTransport>(String wrongService) {
    final service = _queryService;
    if (service == null) {
      throw StateError('No query service set. Call setQueryService() first.');
    }
    if (service is! T) throw StateError(wrongService);
    return service;
  }

  void _requireScope(Object scope) {
    if (!identical(scope, _scope)) {
      throw StateError('The database session or metadata has changed.');
    }
  }
}
