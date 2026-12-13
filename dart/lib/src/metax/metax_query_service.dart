import 'package:jcore/data.dart' as jdata;

import 'metax_gateway.dart';
import 'metax_models.dart';

/// Routes the active session's QueryX operations to the corresponding model.
class MetaXSessionQueryService implements jdata.QueryService {
  MetaXSessionQueryService({
    required MetaXGateway client,
    required Iterable<MetaXModel> models,
    Set<int>? domainIds,
  }) : _domainIds = domainIds == null ? null : Set.unmodifiable(domainIds) {
    // Auxiliary relationship sources grant only their validated read.
    for (final model in client.relatedModels) {
      _services[model.readQueryId] = MetaXQueryService(
        client: client,
        model: model,
      );
    }
    for (final model in models) {
      final service = MetaXQueryService(client: client, model: model);
      for (final queryId in {
        model.readQueryId,
        model.writeQueryId,
        ...model.composedQueryIds,
      }) {
        final previous = _services[queryId];
        if (previous != null && previous.model.id != model.id) {
          throw MetaXApiException(
            'Query $queryId is bound to multiple models.',
          );
        }
        _services[queryId] = service;
      }
    }
  }

  final Set<int>? _domainIds;

  bool _inScope(Object? domain) {
    final allowed = _domainIds;
    return allowed == null || allowed.contains(int.tryParse('$domain'));
  }

  // AIXHub enforces account permissions. Limit the projected rows further to
  // the active channel when the result includes a domain reference.
  jdata.DataModel _project(jdata.DataModel model) {
    final index = model.columnIndexByCode('dxi');
    if (_domainIds == null || index < 0) return model;
    final rows = model.data.where((row) => _inScope(row[index])).toList();
    if (rows.length == model.data.length) return model;
    return jdata.DataModel(
      data: rows,
      meta: model.meta,
      resultMessage: model.resultMessage,
      pagination: model.pagination,
    );
  }

  final _services = <int, MetaXQueryService>{};

  /// Create a fresh cache and query registry for one authorized scope.
  jdata.DbContext createDbContext() =>
      jdata.DbContext(queryService: this)..registerModelQueries([
        for (final MapEntry(key: id, value: service) in _services.entries)
          jdata.ModelQueryBinding(
            queryId: id,
            modelId: service.model.id,
            refreshesCache: id == service.model.readQueryId,
            invalidatesModelIds: {
              if (id == service.model.writeQueryId) service.model.id,
            },
          ),
      ]);

  MetaXQueryService _serviceFor(int queryId) =>
      _services[queryId] ??
      (throw MetaXApiException(
        'Query $queryId is unavailable in this session.',
      ));

  @override
  Future<jdata.DataModel> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    final service = _serviceFor(queryId);
    if (params.containsKey('dxi') && !_inScope(params['dxi'])) {
      throw const MetaXApiException('Domain outside the selected channel.');
    }
    final result = await service.executeQuery(queryId, params);
    return queryId == service.model.readQueryId ? _project(result) : result;
  }

  @override
  Future<List<jdata.DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    final result = await _serviceFor(queryId)
        .executeComposedQuery(queryId, params);
    final groups = result.map(_project).toList();
    if (groups.isNotEmpty &&
        groups.first.data.length != result.first.data.length) {
      throw const MetaXApiException('Record outside the selected channel.');
    }
    return List.unmodifiable(groups);
  }

  @override
  Future<({jdata.DataModel model, jdata.Pagination? pagination})>
  executePagedQuery(int queryId, Map<String, dynamic> params) =>
      _serviceFor(queryId).executePagedQuery(queryId, params);
}

/// Connects the active Surface's queries to its validated MetaX data schema.
class MetaXQueryService implements jdata.QueryService {
  const MetaXQueryService({
    required this.client,
    required this.model,
    this.editedCode,
  });

  final MetaXGateway client;
  final MetaXModel model;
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
    throw MetaXApiException('Query $queryId is unavailable for ${model.name}.');
  }

  @override
  Future<List<jdata.DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    if (!model.composedQueryIds.contains(queryId)) {
      throw MetaXApiException(
        'Query $queryId is unavailable for ${model.name}.',
      );
    }
    // DbContext encodes operation parameters in an op array. The AIXHub
    // MetaX endpoint receives the equivalent flat filter object.
    final values = <String, dynamic>{};
    if (params.containsKey('op') || params.containsKey('data')) {
      final operations = params['op'];
      final data = params['data'];
      if ((data is! List || data.isNotEmpty) ||
          (operations != null && operations is! List)) {
        throw const MetaXApiException('Invalid composed query parameters.');
      }
      for (final operation in operations as List? ?? const []) {
        if (operation is! Map<String, dynamic>) {
          throw const MetaXApiException('Invalid composed query parameters.');
        }
        for (final entry in operation.entries) {
          if (values.containsKey(entry.key)) {
            throw const MetaXApiException(
              'Duplicate composed query parameter.',
            );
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
        throw const MetaXApiException('Invalid composed query ID.');
      }
      values['i'] = number;
    }
    return client.composed(model, queryId, values);
  }

  @override
  Future<({jdata.DataModel model, jdata.Pagination? pagination})>
  executePagedQuery(int queryId, Map<String, dynamic> params) async {
    throw MetaXApiException(
      'Paged queries are not supported for MetaX operations.',
    );
  }
}
