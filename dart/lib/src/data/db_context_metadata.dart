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
        dtxi: field.dt,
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

    this.models._activate(byId, nameMap, codeMap);
    this.types._activate(types);
    this.fields._activate(fields);
    this.queries._activate(queries);
    this.params._activate(params);
  }
}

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
