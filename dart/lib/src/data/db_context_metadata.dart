part of 'db_context.dart';

extension _DbContextMetadata on DbContext {
  /// Generate Meta on-the-fly from FieldX metadata for a model.
  ///
  /// Returns null if model not found or has no fields.
  Meta? _schemaByModelId(int modelId) {
    final model = models.byId(modelId);
    if (model == null) return null;

    final fieldsList = fields.byModel(modelId);
    if (fieldsList.isEmpty) return null;

    final fieldMap = <int, MetaField>{};
    for (final field in fieldsList) {
      final type = types.byId(field.dt);
      if (type == null) {
        throw StateError(
          'Field ${field.i} (${field.c}) references unknown type ${field.dt}',
        );
      }

      fieldMap[field.i] = MetaField(
        c: field.c,
        n: field.n,
        dt: field.dt,
        fk: false, // TODO: Determine from field metadata when available
      );
    }

    return Meta(
      i: model.i,
      d: model.d,
      c: model.c,
      n: model.n,
      mtx: model.mtx,
      txis: const [], // TODO: Link TableX IDs when available
      schema: [fieldMap], // Single group for flat model
    );
  }

  void _activateMetadata(
    List<ModelX> models,
    List<TypeX> types,
    List<FieldX> fields,
    List<QueryX> queries,
    List<ParamX> params,
  ) {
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
      if (!fieldsByModel.containsKey(model.i) ||
          fieldsByModel[model.i]!.isEmpty) {
        throw ArgumentError('Model ${model.i} (${model.c}) has no fields');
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

    this.models.activate(byId, nameMap, codeMap);
    this.types.activate(types);
    this.fields.activate(fields);
    this.queries.activate(queries);
    this.params.activate(params);
  }
}


/// Field registry with lookup by ID and model.
class FieldXRegistry {
  FieldXRegistry();

  Map<int, FieldX> _byId = {};
  Map<int, List<FieldX>> _byModel = {};

  FieldX? byId(int id) => _byId[id];
  List<FieldX> byModel(int modelId) => _byModel[modelId] ?? const [];
  Iterable<int> get ids => _byId.keys;
  Iterable<FieldX> get all => _byId.values;
  bool contains(int id) => _byId.containsKey(id);

  void activate(List<FieldX> fields) {
    _byId = {for (final f in fields) f.i: f};
    _byModel = {};
    for (final field in fields) {
      _byModel.putIfAbsent(field.mxi, () => []).add(field);
    }
    for (final list in _byModel.values) {
      list.sort((a, b) => a.i.compareTo(b.i));
    }
  }

  void clear() {
    _byId = {};
    _byModel = {};
  }
}

/// Query registry with lookup by ID and code.
class QueryRegistry {
  QueryRegistry();

  Map<int, QueryX> _byId = {};
  Map<String, QueryX> _byCode = {};

  QueryX? byId(int id) => _byId[id];
  QueryX? byCode(String code) => _byCode[code];
  Iterable<int> get ids => _byId.keys;
  Iterable<QueryX> get all => _byId.values;
  bool contains(int id) => _byId.containsKey(id);

  void activate(List<QueryX> queries) {
    _byId = {for (final q in queries) q.i: q};
    _byCode = {for (final q in queries) q.c: q};
  }

  void clear() {
    _byId = {};
    _byCode = {};
  }
}

/// Parameter registry with lookup by query and code.
class ParamRegistry {
  ParamRegistry();

  Map<int, List<ParamX>> _byQuery = {};
  Map<int, Map<String, ParamX>> _byQueryCode = {};

  List<ParamX> byQuery(int queryId) => _byQuery[queryId] ?? const [];
  ParamX? byCode(int queryId, String code) => _byQueryCode[queryId]?[code];
  Iterable<int> get queryIds => _byQuery.keys;

  void activate(List<ParamX> params) {
    _byQuery = {};
    _byQueryCode = {};
    for (final param in params) {
      _byQuery.putIfAbsent(param.qxi, () => []).add(param);
      _byQueryCode.putIfAbsent(param.qxi, () => {})[param.c] = param;
    }
  }

  void clear() {
    _byQuery = {};
    _byQueryCode = {};
  }
}
