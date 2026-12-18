import 'package:jcore/jux.dart' as jux;

/// Validated AIXHub UX definitions for one MetaX workspace.
class WorkspaceSchema {
  const WorkspaceSchema._(
    this.workspace,
    this.surface,
    this.surfaces,
    this.panels,
  );

  factory WorkspaceSchema.fromJson(
    Map<String, dynamic> json, {
    String? destinationId,
  }) {
    var workspace = jux.WorkspaceDef.fromJson(
      json['workspace'] as Map<String, dynamic>,
    );
    final surfaces = (json['surfaces'] as List)
        .cast<Map<String, dynamic>>()
        .map(jux.SurfaceDef.fromJson);
    final panels = (json['panels'] as List).cast<Map<String, dynamic>>().map(
      jux.PanelDef.fromJson,
    );
    final registry = <String, jux.IUxDef>{};
    for (final definition in [workspace, ...surfaces, ...panels]) {
      if (registry.containsKey(definition.key)) {
        throw FormatException('Duplicate UX definition ${definition.key}.');
      }
      registry[definition.key] = definition;
    }
    final errors = [
      for (final definition in registry.values)
        ...definition.validate(registry),
    ];
    if (errors.isNotEmpty) throw FormatException(errors.join(' '));

    // A single-purpose host activates only the requested destination and
    // its declared sources. Never fall back to a different start page.
    if (destinationId != null) {
      final destination = workspace.destinations
          .where((d) => d.id == destinationId)
          .singleOrNull;
      if (destination == null) {
        throw FormatException('Missing workspace destination $destinationId.');
      }
      workspace = jux.WorkspaceDef(
        key: workspace.key,
        schemaVersion: workspace.schemaVersion,
        uix: workspace.uix,
        bar: workspace.bar,
        title: workspace.title,
        destinations: List.unmodifiable([destination]),
        initialDestination: destinationId,
        primaryDestinations: List.unmodifiable([destinationId]),
      );
    }

    if (workspace.destinations.isEmpty) {
      throw const FormatException(
        'Workspace requires at least one destination.',
      );
    }

    // Validate and collect all surfaces and panels
    final allPanelKeys = <String>{};
    for (final destination in workspace.destinations) {
      final surface = registry[destination.viewKey] as jux.SurfaceDef?;
      if (surface == null) {
        throw FormatException('Surface ${destination.viewKey} not found.');
      }
      final composition = surface.panels;
      final collectionKey = composition?.mobile.startingPanel;
      if (composition == null ||
          collectionKey == null ||
          registry[collectionKey]?.uix != jux.UIX.collectionPanel ||
          surface.viewModelBinding != 'composed') {
        throw FormatException('Invalid surface for ${destination.id}.');
      }
      final source = (registry[collectionKey]! as jux.PanelDef).dataSchemaRef;
      final mobile = composition.mobile;
      void validateTarget(String key, jux.UIX type) {
        final panel = registry[key];
        if (panel is! jux.PanelDef ||
            panel.uix != type ||
            panel.dataSchemaRef != source) {
          throw FormatException(
            'Invalid ${type.code} binding for ${destination.id}.$key.',
          );
        }
      }

      validateTarget(mobile.startingPanel, jux.UIX.collectionPanel);
      for (final entry in mobile.transitions.entries) {
        switch (entry.key) {
          case 'select_row':
            validateTarget(entry.value, jux.UIX.inspectionPanel);
          case 'create' || 'edit':
            validateTarget(entry.value, jux.UIX.formPanel);
        }
      }
      allPanelKeys.addAll({
        collectionKey,
        ?composition.desktop.center,
        ?composition.desktop.right,
        composition.mobile.startingPanel,
        ...composition.mobile.transitions.values,
      });
    }

    // Use initial destination for backward compatibility
    final initialDestId = workspace.initialDestination;
    final initialDest = workspace.destinations.firstWhere(
      (d) => d.id == initialDestId,
      orElse: () => workspace.destinations.first,
    );
    final initialSurface = registry[initialDest.viewKey] as jux.SurfaceDef;

    // Build surfaces map for multi-destination support
    final surfacesMap = Map<String, jux.SurfaceDef>.unmodifiable({
      for (final destination in workspace.destinations)
        destination.viewKey: registry[destination.viewKey] as jux.SurfaceDef,
    });

    return WorkspaceSchema._(
      workspace,
      initialSurface,
      surfacesMap,
      Map.unmodifiable({
        for (final key in allPanelKeys) key: registry[key] as jux.PanelDef,
      }),
    );
  }

  final jux.WorkspaceDef workspace;
  final jux.SurfaceDef surface;
  final Map<String, jux.SurfaceDef> surfaces;
  final Map<String, jux.PanelDef> panels;

  String get modelCode =>
      panels[surface.panels!.mobile.startingPanel]!.dataSchemaRef;

  String modelCodeForSurface(jux.SurfaceDef surface) =>
      panels[surface.panels!.mobile.startingPanel]!.dataSchemaRef;

  void validateBindings({
    required Set<String> readFields,
    required Set<String> writeFields,
    required int readQueryId,
    required int writeQueryId,
    String? modelCode,
  }) {
    final code = modelCode ?? this.modelCode;
    for (final panel in panels.values) {
      // Skip panels from other models (multi-destination support)
      if (panel.dataSchemaRef != code) {
        continue;
      }
      for (final field in panel.fields) {
        if (!readFields.contains(field.key)) {
          throw FormatException(
            '${panel.key} references unknown field ${field.key}.',
          );
        }
        if (panel.uix != jux.UIX.formPanel) continue;
        final supported = switch (field.control) {
          'display' ||
          'text' ||
          'number' ||
          'int64' ||
          'numeric' ||
          'json_array' ||
          'json_object' ||
          'toggle' => true,
          'domain_selector' => field.key == 'dxi',
          'typex_selector' => const {
            'mtx',
            'ttx',
            'ctx',
            'ftx',
            'qtx',
          }.contains(field.key),
          'dimensional_typex_selector' => field.key == 'ttx',
          'target_kind' => code == 'queryx' && field.key == 'target_kind',
          'datatypex' =>
            field.key == 'dt' && (code == 'fieldx' || code == 'columnx'),
          'parent_model' =>
            (code == 'fieldx' && field.key == 'mxi') ||
                (code == 'queryx' && field.key == 'model_id'),
          'parent_models' => code == 'modelx' && field.key == 'ps',
          'parent_table' =>
            (code == 'columnx' && field.key == 'txi') ||
                (code == 'queryx' && field.key == 'table_id'),
          'parent_query' => code == 'queryx' && field.key == 'p',
          _ => false,
        };
        if (!supported) {
          throw FormatException(
            '${panel.key} has unsupported control ${field.control} for ${field.key}.',
          );
        }
        if (!field.readOnly &&
            field.control != 'display' &&
            !writeFields.contains(field.key)) {
          throw FormatException(
            '${panel.key} cannot write field ${field.key}.',
          );
        }
      }
      for (final command in panel.commands) {
        final expectedQuery = switch (command.command) {
          'refresh' => readQueryId,
          'save' => writeQueryId,
          _ => null,
        };
        if (command.operation != expectedQuery) {
          throw FormatException(
            '${panel.key} has an invalid ${command.command} binding.',
          );
        }
      }
    }
  }
}
