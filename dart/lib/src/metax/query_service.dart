import 'package:jcore/data.dart' as jdata;

import 'api_gateway.dart';
import 'api_models.dart';

/// Routes the active session's QueryX operations to the corresponding model.
class SessionQueryService implements jdata.IQueryService {
  SessionQueryService({
    required ApiGateway client,
    required Iterable<ApiModel> models,
    this._allowsDomain,
    this._domainId,
    this._allowsUpdate,
    this.readOnly = const {},
    this.checkProjection,
  }) {
    // Auxiliary relationship sources grant only their validated read.
    for (final model in client.relatedModels) {
      _services[model.readQueryId] = QueryService(client: client, model: model);
    }
    for (final model in models) {
      final service = QueryService(client: client, model: model);
      for (final queryId in {
        model.readQueryId,
        if (!readOnly.contains(model.code) &&
            model.registeredWrite != null) ...[
          model.writeQueryId,
          ...model.composedQueryIds,
        ],
      }) {
        final previous = _services[queryId];
        if (previous != null && previous.model.id != model.id) {
          throw ApiException('Query $queryId is bound to multiple models.');
        }
        _services[queryId] = service;
      }
    }
  }

  final Set<String> readOnly;
  final void Function(ApiModel, jdata.DataModel)? checkProjection;
  final bool Function(int)? _allowsDomain;
  final int? _domainId;
  final bool Function(int modelId, Object? recordId)? _allowsUpdate;

  void _checkDomain() {
    if (_domainId != null && !_inScope(_domainId)) {
      throw const ApiException('The selected domain is no longer available.');
    }
  }

  bool _inScope(Object? domain) {
    final allowed = _allowsDomain;
    if (allowed == null) return true;
    final id = int.tryParse('$domain');
    return id != null && allowed(id);
  }

  // AIXHub enforces account permissions. Limit the projected rows further to
  // the active channel when the result includes a domain reference.
  jdata.DataModel _project(jdata.DataModel model, {bool activeOnly = false}) {
    final index = model.columnIndexByCode('dxi');
    if (index < 0 && _domainId != null) {
      throw const ApiException('Missing domain in query result.');
    }
    if (_allowsDomain == null || index < 0) return model;
    final status = model.columnIndexByCode('a');
    final rows = model.data
        .where(
          (row) =>
              _inScope(row[index]) &&
              (!activeOnly ||
                  (status >= 0 &&
                      (row[status] == true || '${row[status]}' == '1'))),
        )
        .toList();
    if (rows.length == model.data.length) return model;
    return jdata.DataModel(
      data: rows,
      meta: model.meta,
      resultMessage: model.resultMessage,
      pagination: model.pagination,
    );
  }

  final _services = <int, QueryService>{};

  // Secondary lists and persisted MapX previews can change on endpoint writes.
  // Resolve dependencies only from projections available in this session.
  static const _editors = {'modelx', 'fieldx', 'tablex', 'columnx'};

  Set<int> _affected(ApiModel model) => {
    model.id,
    if (_domainId != null &&
        (_editors.contains(model.code) || model.code == 'mapx'))
      for (final service in _services.values)
        if (_editors.contains(service.model.code)) service.model.id,
  };

  /// Create a fresh cache and query registry for one authorized scope.
  jdata.DbContext createDbContext() =>
      jdata.DbContext(queryService: this)..registerModelQueries([
        for (final MapEntry(key: id, value: service) in _services.entries)
          jdata.ModelQueryBinding(
            queryId: id,
            modelId: service.model.id,
            refreshesCache: id == service.model.readQueryId,
            completeCollection:
                _domainId != null &&
                _editors.contains(service.model.code) &&
                id == service.model.readQueryId,
            invalidatesModelIds: id == service.model.registeredWrite
                ? _affected(service.model)
                : const {},
          ),
      ]);

  QueryService _serviceFor(int queryId) =>
      _services[queryId] ??
      (throw ApiException('Query $queryId is unavailable in this session.'));

  @override
  Future<jdata.DataModel> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    final service = _serviceFor(queryId);
    if (params.containsKey('dxi') && !_inScope(params['dxi'])) {
      throw const ApiException('Domain outside the selected channel.');
    }
    final read = queryId == service.model.readQueryId;
    final domain = _domainId;
    if (domain == null) {
      final result = await service.executeQuery(queryId, params);
      return read ? _project(result) : result;
    }

    // Bind the domain at the data boundary. Updates keep the sparse RecordX
    // payload and can target only a row from this scope's projection.
    _checkDomain();
    final insert = params['i'] == 0 || params['i'] == BigInt.zero;
    if (!read &&
        !insert &&
        (_allowsUpdate?.call(service.model.id, params['i']) != true ||
            params.containsKey('dxi'))) {
      throw const ApiException('Record outside the selected domain.');
    }
    final request = <String, dynamic>{
      ...params,
      if (read || insert) 'dxi': domain,
      if (read) 'a': 1,
    };
    if (read &&
        _editors.contains(service.model.code) &&
        !params.keys.any(
          const {'i', 'c', 'limit', 'after_i', '_capability'}.contains,
        )) {
      final rows = await _collection(service, request);
      _checkDomain();
      checkProjection?.call(service.model, rows);
      return rows;
    }
    final result = await service.executeQuery(queryId, request);
    _checkDomain();
    if (read) checkProjection?.call(service.model, result);
    final projected = _project(result);
    if (!read && projected.data.length != result.data.length) {
      throw const ApiException('Saved record outside the selected domain.');
    }
    return projected;
  }

  /// Fetch bounded, ID-ordered pages. DbContext receives one complete snapshot
  /// so the editable scope includes records beyond the first page.
  Future<jdata.DataModel> _collection(
    QueryService service,
    Map<String, dynamic> request,
  ) async {
    const size = 100;
    final rows = <List<dynamic>>[];
    jdata.DataModel? first;
    BigInt? after;
    while (true) {
      final page = await service.executeQuery(service.model.readQueryId, {
        ...request,
        'limit': size,
        'after_i': ?after,
      });
      _checkDomain();
      first ??= page;
      if (!page.isSuccess ||
          page.modelId != service.model.id ||
          page.data.length > size ||
          page.meta.length != first.meta.length) {
        throw const ApiException('Invalid collection page.');
      }
      for (var i = 0; i < page.meta.length; i++) {
        final a = first.meta[i];
        final b = page.meta[i];
        if ((a.i, a.c, a.t, a.p, a.dt) != (b.i, b.c, b.t, b.p, b.dt)) {
          throw const ApiProjectionMismatch(
            'Collection projection changed during refresh.',
          );
        }
      }
      if (after == null && page.data.length < size) {
        return _project(page, activeOnly: true);
      }
      final index = page.columnIndexByCode('i');
      if (index < 0) throw const ApiException('Missing collection ID.');
      for (final row in page.data) {
        final id = BigInt.tryParse('${row[index]}');
        if (id == null || id <= (after ?? BigInt.zero)) {
          throw const ApiException(
            'Collection IDs must advance between pages.',
          );
        }
        after = id;
      }
      rows.addAll(_project(page, activeOnly: true).data);
      if (page.data.length < size) {
        return jdata.DataModel(data: rows, meta: first.meta);
      }
    }
  }

  @override
  Future<List<jdata.DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    _checkDomain();
    final result = await _serviceFor(queryId)
        .executeComposedQuery(queryId, params);
    _checkDomain();
    final groups = result.map(_project).toList();
    if (groups.isNotEmpty &&
        groups.first.data.length != result.first.data.length) {
      throw const ApiException('Record outside the selected channel.');
    }
    return List.unmodifiable(groups);
  }

  @override
  Future<({jdata.DataModel model, jdata.Pagination? pagination})>
  executePagedQuery(int queryId, Map<String, dynamic> params) =>
      _serviceFor(queryId).executePagedQuery(queryId, params);
}

/// Connects the active Surface's queries to its validated MetaX data schema.
class QueryService implements jdata.IQueryService {
  const QueryService({
    required this.client,
    required this.model,
    this.editedCode,
  });

  final ApiGateway client;
  final ApiModel model;
  final String? Function()? editedCode;

  @override
  Future<jdata.DataModel> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    if (queryId == model.readQueryId) {
      return client.list(
        model,
        filters: params.isEmpty ? const {'active_only': true} : params,
      );
    }
    if (queryId == model.writeQueryId) {
      // RecordX has already built the flat sparse payload. The older
      // ComposedViewModel can still supply an omitted code separately.
      final code = params.containsKey('c') ? null : editedCode?.call();
      return client.saveResult(
        model,
        code == null ? params : {...params, 'c': code},
      );
    }
    throw ApiException('Query $queryId is unavailable for ${model.name}.');
  }

  @override
  Future<List<jdata.DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    if (!model.composedQueryIds.contains(queryId)) {
      throw ApiException('Query $queryId is unavailable for ${model.name}.');
    }
    // DbContext encodes operation parameters in an op array. The AIXHub
    // MetaX endpoint receives the equivalent flat filter object.
    final values = <String, dynamic>{};
    if (params.containsKey('op') || params.containsKey('data')) {
      final operations = params['op'];
      final data = params['data'];
      if ((data is! List || data.isNotEmpty) ||
          (operations != null && operations is! List)) {
        throw const ApiException('Invalid composed query parameters.');
      }
      for (final operation in operations as List? ?? const []) {
        if (operation is! Map<String, dynamic>) {
          throw const ApiException('Invalid composed query parameters.');
        }
        for (final entry in operation.entries) {
          if (values.containsKey(entry.key)) {
            throw const ApiException('Duplicate composed query parameter.');
          }
          values[entry.key] = entry.value;
        }
      }
    } else {
      values.addAll(params);
    }
    // JCore's request encoder represents BigInt parameters as strings.
    // Query 217 uses a numeric INT64 ID on the compact wire.
    final id = values['i'];
    if (id is String) {
      final number = BigInt.tryParse(id);
      if (number == null) {
        throw const ApiException('Invalid composed query ID.');
      }
      values['i'] = number;
    }
    return client.composed(model, queryId, values);
  }

  @override
  Future<({jdata.DataModel model, jdata.Pagination? pagination})>
  executePagedQuery(int queryId, Map<String, dynamic> params) async {
    throw ApiException('Paged queries are not supported for MetaX operations.');
  }
}
