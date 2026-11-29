/// Session-scoped database context and model and schema registries.
library;

import 'package:jcore/metax.dart';

import 'composed_row_decoder.dart';
import 'jx_row.dart';
import 'jx_schema.dart';
import 'jx_table.dart';
import 'query_service.dart';
import 'record_x.dart';

/// Coordinates metadata, query results, and drafts for one session.
///
/// Create a context for each session and inject it into its consumers. The
/// [instance] singleton remains available for apps with one active session.
class DbContext {
  DbContext({this._queryService});

  static final DbContext instance = DbContext();

  final ModelRegistry models = ModelRegistry._();
  final TypeXRegistry types = TypeXRegistry._();
  final FieldXRegistry fields = FieldXRegistry._();
  final QueryRegistry queries = QueryRegistry._();
  final ParamRegistry params = ParamRegistry._();

  static final _rowOrigins = Expando<_RecordOrigin>();
  static final _draftScopes = Expando<Object>();

  QueryTransport? _queryService;
  Map<int, JxResultProjection> _projections = {};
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

  /// Fetch a flat JX result as one schema and a matrix of positional rows.
  ///
  /// An active query projection supplies its schema. For a tabular query
  /// without a registered projection, pass its exact ordered [schema].
  /// The caller holds the returned table for as long as it needs the result.
  Future<JxTable> fetchTable({
    required int queryId,
    JxSchema? schema,
    Map<String, dynamic> params = const {},
    String? timezone,
  }) async {
    final service = _requireService<JxQueryService>(
      'Fetching a JX table requires a JxQueryService.',
    );
    final scope = _scope;
    final projection = _projections[queryId];
    if (projection != null && projection.sections.isNotEmpty) {
      throw ArgumentError('Query $queryId has a composed result.');
    }
    final resultSchema = projection?.schema ?? schema;
    if (resultSchema == null) {
      throw ArgumentError(
        'An ordered result schema is required for query $queryId.',
      );
    }
    final response = await service.executeJxQuery(queryId, params);
    _requireScope(scope);
    return JxTable.fromJson(
      body: response.body,
      encoding: response.encoding,
      schema: resultSchema,
      timezone: timezone,
    );
  }

  /// Fetch a record using the active projection for the effective query.
  Future<JxRow> fetchRecord({
    required int modelId,
    required int recordId,
    int queryId = 5000,
  }) => _queryRecord(queryId, modelId, recordId);

  /// Open a row for editing in this scope.
  ///
  /// A row returned by this context carries its record identity and version.
  RecordX openForEdit(JxRow row, {required int modelId, int? recordId}) {
    final origin = _checkRow(row, modelId, recordId);
    final draft = RecordX(
      modelId: modelId,
      recordId: recordId ?? origin?.recordId,
      schemaVersion: 1,
      recordVersion: origin?.recordVersion ?? _recordVersion(row.byCode('v')),
      cachedRow: row,
      sectionIdentityCodes: origin?.sectionIdentityCodes ?? const {},
    );
    _draftScopes[draft] = _scope;
    return draft;
  }

  /// Open an insert draft bound to this scope.
  RecordX openForCreate({required int modelId, int queryId = 5001}) {
    final projection = _recordProjection(modelId, queryId);
    final draft = RecordX(
      modelId: modelId,
      schemaVersion: 1,
      sectionIdentityCodes: projection?.sectionIdentityCodes ?? const {},
    );
    _draftScopes[draft] = _scope;
    return draft;
  }

  /// Save the draft using its record version and decode the returned record.
  ///
  /// A standalone draft becomes bound to the context on its first save. For an
  /// app-created draft, use [openForEdit] or [openForCreate] to bind it earlier.
  Future<JxRow> saveChanges(RecordX record, {int queryId = 5001}) async =>
      _queryRecord(queryId, record.modelId, record.recordId, draft: record);

  /// Bind a UI instance to a model's cached table.
  ///
  /// The UI receives the current table immediately if available, then future
  /// updates. Call [unbindModel] when the UI is dismissed or released.
  void bindModel({
    required int modelId,
    required String uiId,
    required void Function(JxTable table, int revision) callback,
  }) {
    final bindings = _modelBindings.putIfAbsent(modelId, () => {});
    bindings[uiId] = (uiId: uiId, callback: callback);

    // Check for cached table
    final cached = _modelTables[modelId];
    final hasCache = cached != null;

    _logCacheOperation(
      'BIND',
      modelId: modelId,
      revision: cached?.revision,
      reason: 'uiId="$uiId" totalBindings=${bindings.length} hasCache=$hasCache',
    );

    // Deliver current table if available
    if (cached != null) {
      try {
        callback(cached.table, cached.revision);
        _logCacheOperation(
          'BIND_IMMEDIATE_DELIVERY',
          modelId: modelId,
          revision: cached.revision,
          queryId: cached.queryId,
          requestTime: cached.fetchRequestTime,
          responseTime: cached.fetchResponseTime,
          rowCount: cached.table.rowCount,
          reason: 'uiId="$uiId" delivered cached table',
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

  /// Unbind a UI instance from a model.
  ///
  /// Idempotent - safe to call multiple times or when not bound.
  void unbindModel({required int modelId, required String uiId}) {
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

  /// Get the cached table for a model, if available.
  JxTable? getCachedTable(int modelId) {
    final cached = _modelTables[modelId];

    if (cached != null) {
      final age = DateTime.now().millisecondsSinceEpoch - cached.fetchResponseTime;
      _logCacheOperation(
        'CACHE_HIT',
        modelId: modelId,
        revision: cached.revision,
        queryId: cached.queryId,
        requestTime: cached.fetchRequestTime,
        responseTime: cached.fetchResponseTime,
        rowCount: cached.table.rowCount,
        reason: 'age=${age}ms',
      );
    } else {
      _logCacheOperation(
        'CACHE_MISS',
        modelId: modelId,
      );
    }

    return cached?.table;
  }

  /// Generate JxSchema on-the-fly from FieldX metadata for a model.
  ///
  /// Returns null if model has no fields or if type information is incomplete.
  JxSchema? _schemaByModelId(int modelId) {
    final fieldsList = fields.byModel(modelId);
    if (fieldsList.isEmpty) return null;

    final jxFields = <JxField>[];
    for (final field in fieldsList) {
      final type = types.byId(field.dt);
      if (type == null) {
        throw StateError(
          'Field ${field.i} (${field.c}) references unknown type ${field.dt}',
        );
      }

      jxFields.add(JxField(
        i: field.i,
        c: field.c,
        n: field.n,
        typeId: field.dt,
        typeCode: type.c,
        typeName: type.n,
      ));
    }

    return jxFields.isEmpty ? null : JxSchema(jxFields);
  }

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

  /// Generate a unique key for request deduplication.
  String _makeRequestKey(int queryId, Map<String, dynamic> op, dynamic data) {
    // Sort op keys for deterministic key generation
    final sortedKeys = op.keys.toList()..sort();
    final opStr = sortedKeys.map((k) => '$k=${op[k]}').join(',');
    final dataStr = data.toString();
    return '$queryId:$opStr:$dataStr';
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
  }) async {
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
    final future = _executeQueryImpl(queryId, query, op, data, cache, queryParams);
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
    final request = _encodeRequest(op, data, queryParams);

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

        final projection = _projections[queryId];
        final schema = projection?.schema ?? _schemaByModelId(query.modelId!);
        if (schema == null) {
          throw StateError('No schema available for model ${query.modelId}');
        }

        final table = JxTable.fromJson(
          body: response.body,
          encoding: response.encoding,
          schema: schema,
        );

        _logCacheOperation(
          'FETCH_COMPLETE',
          modelId: query.modelId,
          queryId: queryId,
          requestTime: fetchRequestTime,
          responseTime: fetchResponseTime,
          duration: fetchResponseTime - fetchRequestTime,
          rowCount: table.rowCount,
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

  JxTable _cacheAndNotify(
    int modelId,
    int queryId,
    JxTable table,
    Object scope,
    int requestScope,
    int fetchRequestTime,
    int fetchResponseTime,
  ) {
    // Check if this is still the newest request for this model
    final cached = _modelTables[modelId];
    if (cached != null && requestScope < cached.revision) {
      // An older request - don't update cache, but return the new table
      _logCacheOperation(
        'CACHE_SKIP_OLD',
        modelId: modelId,
        queryId: queryId,
        requestTime: fetchRequestTime,
        responseTime: fetchResponseTime,
        revision: requestScope,
        cachedRevision: cached.revision,
        reason: 'Older request (rev $requestScope < cached rev ${cached.revision})',
      );
      return table;
    }

    // Update cache
    final revision = ++_revision;
    _modelTables[modelId] = (
      table: table,
      revision: revision,
      scope: scope,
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
      rowCount: table.rowCount,
      previousRevision: cached?.revision,
    );

    // Notify bound UIs
    final bindingCount = _notifyBindings(modelId, table, revision);

    if (bindingCount > 0) {
      _logCacheOperation(
        'NOTIFY_BINDINGS',
        modelId: modelId,
        revision: revision,
        bindingCount: bindingCount,
      );
    }

    return table;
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
    final parts = <String>[
      '[$timestamp]',
      'DbContext.$operation',
    ];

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

  int _notifyBindings(int modelId, JxTable table, int revision) {
    final bindings = _modelBindings[modelId];
    if (bindings == null) return 0;

    var notifiedCount = 0;
    for (final binding in bindings.values) {
      try {
        binding.callback(table, revision);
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

  Map<String, dynamic> _encodeRequest(
    Map<String, dynamic> op,
    dynamic data,
    List<ParamX> params,
  ) {
    return <String, dynamic>{
      if (op.isNotEmpty) 'op': _buildOpArray(op, params),
      'data': _encodeData(data),
    };
  }

  List<Map<String, dynamic>> _buildOpArray(
    Map<String, dynamic> op,
    List<ParamX> params,
  ) {
    return op.entries.map((e) => {e.key: e.value}).toList();
  }

  dynamic _encodeData(dynamic data) {
    if (data is List) {
      return data.map(_encodeValue).toList();
    } else if (data is Map) {
      return data.map((k, v) => MapEntry(k, _encodeValue(v)));
    }
    return data;
  }

  dynamic _encodeValue(dynamic value) {
    // Encode BigInt as exact integer (not string)
    if (value is BigInt) {
      return value;
    }
    // Keep other values as-is
    // Full implementation would handle Numeric with scale preservation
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

  Future<JxRow> _queryRecord(
    int queryId,
    int modelId,
    int? recordId, {
    RecordX? draft,
  }) async {
    final service = _requireService<QueryService>(
      'Fetching and saving records requires a QueryService.',
    );
    final scope = _scope;
    if (draft != null) _checkDraft(draft);
    final projection = _recordProjection(modelId, queryId);
    if (draft != null) _draftScopes[draft] = scope;

    final result = await service.executeQuery(
      queryId,
      draft?.toJson() ?? {'i': recordId},
    );
    _requireScope(scope);
    return _decodeResult(
      result,
      projection,
      modelId,
      draft != null && recordId == 0 ? null : recordId,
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

  void _checkDraft(RecordX draft) {
    final scope = _draftScopes[draft];
    if (scope != null) _requireScope(scope);

    final row = draft.cachedRow;
    if (row == null) return;
    final origin = _checkRow(row, draft.modelId, draft.recordId);
    if (origin == null) return;
    if ((origin.recordId != null && draft.recordId != origin.recordId) ||
        (origin.recordVersion != null &&
            draft.recordVersion != origin.recordVersion)) {
      throw ArgumentError(
        'The draft must use the loaded record ID and version.',
      );
    }
  }

  void _requireScope(Object scope) {
    if (!identical(scope, _scope)) {
      throw StateError('The database session or metadata has changed.');
    }
  }

  _RecordOrigin? _checkRow(JxRow row, int modelId, int? recordId) {
    final origin = _rowOrigins[row];
    if (origin != null) {
      _requireScope(origin.scope);
      if (origin.modelId != modelId ||
          (recordId != null &&
              origin.recordId != null &&
              recordId != origin.recordId)) {
        throw ArgumentError('The row belongs to a different model or record.');
      }
    }
    return origin;
  }

  JxResultProjection? _recordProjection(int modelId, int queryId) {
    final model = models.byId(modelId);
    if (model == null) throw ArgumentError('Model not found: $modelId');

    final projection = _projections[queryId];
    if (projection == null && model.isComposed) {
      throw StateError('No result projection registered for query $queryId.');
    }
    if (projection != null && projection.modelId != modelId) {
      throw ArgumentError(
        'Result projection for query $queryId belongs to model '
        '${projection.modelId}, not $modelId.',
      );
    }
    return projection;
  }

  JxRow _decodeResult(
    Object? result,
    JxResultProjection? projection,
    int modelId,
    int? recordId,
  ) {
    // Activation requires a fallback schema for every active model.
    final row =
        projection?.decode(result) ??
        decodeRecord(result, _schemaByModelId(modelId)!);
    final data = result as Map<String, Object?>;
    final resultId = data['i'];
    if (resultId is int && resultId > 0) {
      if (recordId != null && recordId != resultId) {
        throw FormatException('Expected record $recordId, got $resultId.');
      }
      recordId = resultId;
    }
    _rowOrigins[row] = (
      scope: _scope,
      modelId: modelId,
      recordId: recordId,
      recordVersion: _recordVersion(data['v']),
      sectionIdentityCodes: projection?.sectionIdentityCodes ?? const {},
    );
    return row;
  }

  static int? _recordVersion(Object? value) {
    if (value == null) return null;
    if (value is int && value >= 0) return value;
    throw FormatException('Invalid record version: $value.');
  }

  /// Replace the registries and invalidate rows and drafts from prior metadata.
  ///
  /// Model codes and IDs must be unique. Display names may repeat; lookup by
  /// an ambiguous name throws. Projections are keyed by effective query ID.
  /// Query and parameter definitions are validated and registered.
  void activate({
    required List<ModelX> models,
    required List<TypeX> types,
    required List<FieldX> fields,
    Map<int, JxResultProjection> projections = const {},
    List<QueryX> queries = const [],
    List<ParamX> params = const [],
  }) {
    final byId = <int, ModelX>{};
    final nameMap = <String, List<int>>{};
    final codeMap = <String, ModelX>{};

    for (final model in models) {
      if (byId.containsKey(model.i)) {
        throw ArgumentError('Duplicate model ID: ${model.i}');
      }
      byId[model.i] = model;
      nameMap.putIfAbsent(model.n, () => []).add(model.i);
      final existing = codeMap[model.c];
      if (existing != null) {
        throw ArgumentError(
          'Duplicate model code: ${model.c} (IDs ${existing.i}, ${model.i})',
        );
      }
      codeMap[model.c] = model;
    }

    // Validate that each model has fields
    final fieldsByModel = <int, List<FieldX>>{};
    for (final field in fields) {
      fieldsByModel.putIfAbsent(field.mxi, () => []).add(field);
    }
    for (final model in models) {
      if (!fieldsByModel.containsKey(model.i) || fieldsByModel[model.i]!.isEmpty) {
        throw ArgumentError('Model ${model.i} (${model.c}) has no fields');
      }
    }

    for (final entry in projections.entries) {
      if (!byId.containsKey(entry.value.modelId)) {
        throw ArgumentError(
          'Query ${entry.key} projects inactive model ${entry.value.modelId}.',
        );
      }
    }

    // Validate queries
    final queryIds = <int>{};
    for (final query in queries) {
      if (!queryIds.add(query.i)) {
        throw ArgumentError('Duplicate query ID: ${query.i}');
      }
    }

    // Validate parameters
    for (final param in params) {
      if (!queryIds.contains(param.qxi)) {
        throw ArgumentError(
          'Parameter ${param.i} references inactive query ${param.qxi}.',
        );
      }
    }

    this.models._activate(byId, nameMap, codeMap);
    this.types._activate(types);
    this.fields._activate(fields);
    this.queries._activate(queries);
    this.params._activate(params);
    _projections = Map.of(projections);
    _modelTables = {};
    _modelBindings = {};
    _revision = 0;
    _scope = Object();
  }

  /// Clear metadata and invalidate outstanding requests, rows, and drafts.
  void clear() {
    final cachedModelCount = _modelTables.length;
    final totalBindings = _modelBindings.values.fold(0, (sum, m) => sum + m.length);
    final inflightCount = _inflightRequests.length;

    models._clear();
    types._clear();
    fields._clear();
    queries._clear();
    params._clear();
    _projections = {};
    _modelTables = {};
    _modelBindings = {};
    _inflightRequests = {};
    _queryService = null;
    _scope = Object();

    _logCacheOperation(
      'CLEAR',
      reason: 'cleared cachedModels=$cachedModelCount totalBindings=$totalBindings inflightRequests=$inflightCount',
    );
  }
}

typedef _RecordOrigin = ({
  Object scope,
  int modelId,
  int? recordId,
  int? recordVersion,
  Map<String, String> sectionIdentityCodes,
});

typedef _CachedTable = ({
  JxTable table,
  int revision,
  Object scope,
  int fetchRequestTime,
  int fetchResponseTime,
  int queryId,
});

typedef _Binding = ({
  String uiId,
  void Function(JxTable table, int revision) callback,
});

/// Model registry with lookup by ID, name, and code.
class ModelRegistry {
  ModelRegistry._();

  Map<int, ModelX> _byId = {};
  Map<String, List<int>> _byName = {};
  Map<String, ModelX> _byCode = {};

  /// Look up model by ID.
  ///
  /// Returns null if not found.
  ModelX? byId(int id) => _byId[id];

  /// Look up model by name.
  ///
  /// Throws [ArgumentError] if the name is ambiguous (multiple models with
  /// the same name exist in the active scope).
  ///
  /// Returns null if not found.
  ModelX? byName(String name) {
    final ids = _byName[name];
    if (ids == null || ids.isEmpty) return null;
    if (ids.length > 1) {
      throw ArgumentError(
        'Ambiguous model name "$name": matches ${ids.length} models '
        '(IDs: ${ids.join(", ")})',
      );
    }
    return _byId[ids.first];
  }

  /// Look up model by code.
  ///
  /// Returns null if not found.
  ModelX? byCode(String code) => _byCode[code];

  /// Get all active model IDs.
  Iterable<int> get ids => _byId.keys;

  /// Get all active models.
  Iterable<ModelX> get all => _byId.values;

  /// Check if a model ID is active.
  bool contains(int id) => _byId.containsKey(id);

  void _activate(
    Map<int, ModelX> byId,
    Map<String, List<int>> nameMap,
    Map<String, ModelX> codeMap,
  ) {
    _byId = byId;
    _byName = nameMap;
    _byCode = codeMap;
  }

  void _clear() {
    _byId = {};
    _byName = {};
    _byCode = {};
  }
}

/// Type registry with lookup by ID.
class TypeXRegistry {
  TypeXRegistry._();

  Map<int, TypeX> _byId = {};

  /// Look up type by ID.
  ///
  /// Returns null if not found.
  TypeX? byId(int id) => _byId[id];

  /// Get all active type IDs.
  Iterable<int> get ids => _byId.keys;

  /// Get all active types.
  Iterable<TypeX> get all => _byId.values;

  /// Check if a type ID is active.
  bool contains(int id) => _byId.containsKey(id);

  void _activate(List<TypeX> types) {
    _byId = {for (final t in types) t.i: t};
  }

  void _clear() {
    _byId = {};
  }
}

/// Field registry with lookup by ID and model.
class FieldXRegistry {
  FieldXRegistry._();

  Map<int, FieldX> _byId = {};
  Map<int, List<FieldX>> _byModel = {};

  /// Look up field by ID.
  ///
  /// Returns null if not found.
  FieldX? byId(int id) => _byId[id];

  /// Get all fields for a model, ordered by field ID.
  ///
  /// Returns empty list if model has no fields.
  List<FieldX> byModel(int modelId) => _byModel[modelId] ?? const [];

  /// Get all active field IDs.
  Iterable<int> get ids => _byId.keys;

  /// Get all active fields.
  Iterable<FieldX> get all => _byId.values;

  /// Check if a field ID is active.
  bool contains(int id) => _byId.containsKey(id);

  void _activate(List<FieldX> fields) {
    _byId = {for (final f in fields) f.i: f};
    _byModel = {};
    for (final field in fields) {
      _byModel.putIfAbsent(field.mxi, () => []).add(field);
    }
    // Sort fields by ID within each model
    for (final list in _byModel.values) {
      list.sort((a, b) => a.i.compareTo(b.i));
    }
  }

  void _clear() {
    _byId = {};
    _byModel = {};
  }
}

/// Query registry with lookup by ID and code.
class QueryRegistry {
  QueryRegistry._();

  Map<int, QueryX> _byId = {};
  Map<String, QueryX> _byCode = {};

  /// Look up query by ID.
  QueryX? byId(int id) => _byId[id];

  /// Look up query by code.
  QueryX? byCode(String code) => _byCode[code];

  /// Get all active query IDs.
  Iterable<int> get ids => _byId.keys;

  /// Get all active queries.
  Iterable<QueryX> get all => _byId.values;

  /// Check if a query ID is active.
  bool contains(int id) => _byId.containsKey(id);

  void _activate(List<QueryX> queries) {
    _byId = {for (final q in queries) q.i: q};
    _byCode = {for (final q in queries) q.c: q};
  }

  void _clear() {
    _byId = {};
    _byCode = {};
  }
}

/// Parameter registry with lookup by query and code.
class ParamRegistry {
  ParamRegistry._();

  Map<int, List<ParamX>> _byQuery = {};
  Map<int, Map<String, ParamX>> _byQueryCode = {};

  /// Get all parameters for a query.
  List<ParamX> byQuery(int queryId) => _byQuery[queryId] ?? const [];

  /// Look up parameter by query ID and code.
  ParamX? byCode(int queryId, String code) => _byQueryCode[queryId]?[code];

  /// Get all active query IDs that have parameters.
  Iterable<int> get queryIds => _byQuery.keys;

  void _activate(List<ParamX> params) {
    _byQuery = {};
    _byQueryCode = {};
    for (final param in params) {
      _byQuery.putIfAbsent(param.qxi, () => []).add(param);
      _byQueryCode.putIfAbsent(param.qxi, () => {})[param.c] = param;
    }
  }

  void _clear() {
    _byQuery = {};
    _byQueryCode = {};
  }
}
