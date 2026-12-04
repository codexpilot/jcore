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

