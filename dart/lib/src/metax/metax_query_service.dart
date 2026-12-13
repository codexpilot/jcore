import 'package:jcore/data.dart' as jdata;

import 'metax_gateway.dart';
import 'metax_models.dart';

/// Routes the active session's QueryX operations to the corresponding model.
class MetaXSessionQueryService implements jdata.QueryService {
  MetaXSessionQueryService({
    required MetaXGateway client,
    required Iterable<MetaXModel> models,
  }) {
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
  ) => _serviceFor(queryId).executeQuery(queryId, params);

  @override
  Future<List<jdata.DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) => _serviceFor(queryId).executeComposedQuery(queryId, params);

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
      return client.list(model, filters: {...params, 'active_only': true});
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
