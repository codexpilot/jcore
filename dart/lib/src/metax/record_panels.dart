part of 'panel_session.dart';

const _steps = {'first', 'previous', 'next', 'last'};
const _inspectionLinks = {'open_related': 'related', 'open_rules': 'mapx'};
// A Collection can be standalone in one editor and dependent in another.
// Only an explicit placement binding may select the operation.
final _recordActions = [
  ActionXContract('record.refresh', 'refresh', ActionXKind.data, {
    'collection': 'refresh',
    'related': 'refresh_related',
    'mapx': 'refresh_related',
  }),
  ActionXContract('record.back', 'back', ActionXKind.navigate, {
    for (final role in ['inspection', 'form', 'related', 'mapx']) role: 'back',
  }),
  for (final key in ['create', ..._steps])
    ActionXContract('record.$key', key, ActionXKind.navigate, {
      'collection': key,
    }),
  for (final key in ['edit', ..._inspectionLinks.keys])
    ActionXContract('record.$key', key, ActionXKind.navigate, {
      'inspection': key,
    }),
  ActionXContract('record.save', 'save', ActionXKind.data, {'form': 'save'}),
  ActionXContract('record.cancel', 'cancel', ActionXKind.navigate, {
    'form': 'cancel',
  }),
];

PanelActionContract _action(
  String event, [
  Map<String, PanelValueType> args = const {},
]) => (event: event, arguments: args, literals: const {});
final PanelControllerContract _contract = (
  states: {
    for (final key in [
      'selectedRecordId',
      'selectedRelatedId',
      'selectedMapId',
    ])
      key: PanelValueType.id,
    'draft': PanelValueType.draft,
    'isSaving': PanelValueType.flag,
  },
  actions: {
    for (final key in ['select_row', 'select_related', 'select_mapx'])
      key: _action('select', {'recordId': PanelValueType.id}),
    for (final contract in _recordActions)
      for (final operation in contract.operations.values)
        operation: _action(contract.event, contract.inputs),
    'update_field': _action('change', {
      'field': PanelValueType.field,
      'value': PanelValueType.value,
    }),
  },
);

// A browser shares the record bindings and dispatcher but cannot bind a
// mutation, even when another destination can edit the same model.
final PanelControllerContract _browseContract = (
  states: {'selectedRecordId': PanelValueType.id},
  actions: {
    for (final key in ['select_row', 'refresh', 'back'])
      key: _contract.actions[key]!,
  },
);

/// The records controller fixes the meaning of each slot, never the model's
/// fields or query IDs. Authorize each role before attaching any listeners.
final class RecordPanels {
  static void validate(PanelSurface surface) {
    final p = surface.placements;
    final browse = surface.controller == 'browse';
    final roles = browse
        ? const {'collection', 'inspection'}
        : const {'collection', 'inspection', 'form', 'related', 'mapx'};
    if (p.length != roles.length ||
        !p.keys.toSet().containsAll(roles) ||
        surface.initialPlacement != 'collection') {
      throw const FormatException('Invalid record placements.');
    }
    final code = p['collection']!.content.definition.dataSchemaRef;
    for (final e in p.entries) {
      final key = e.key;
      final def = e.value.content.definition;
      final relation = e.value.relationship;
      final dependent = key == 'related' || key == 'mapx';
      final expected = switch (key) {
        'inspection' => UIX.inspectionPanel,
        'form' => UIX.formPanel,
        _ => UIX.collectionPanel,
      };
      if (def.uix != expected ||
          (dependent
              ? relation?.parent != code
              : relation != null || def.dataSchemaRef != code)) {
        throw FormatException('Incompatible $key binding.');
      }
      if (expected == UIX.collectionPanel) {
        final (selection, action) = switch (key) {
          'mapx' => ('selectedMapId', 'select_mapx'),
          'related' => ('selectedRelatedId', 'select_related'),
          _ => ('selectedRecordId', 'select_row'),
        };
        if (e.value.inputs['selectedId'] != selection ||
            e.value.events['select']?.action != action) {
          throw FormatException('Invalid $key events or selection.');
        }
      } else if (e.value.inputs['recordId'] != 'selectedRecordId') {
        throw FormatException('Invalid $key selection.');
      }
    }
    if (browse) return;
    if (p['mapx']!.relationship!.target != 'mapx' ||
        p['related']!.relationship!.field == null &&
            !const {
              'column_fields',
              'field_columns',
            }.contains(p['related']!.relationshipKey)) {
      throw const FormatException('Unknown relationship resolver.');
    }
  }

  RecordPanels._(
    this.session,
    this.destination,
    this.surface, {
    RecordPanels? primary,
    this.side,
  }) : _primary = primary {
    final primaryModel = session.models[model]!;
    final child = surface.placements['related'];
    final relation = child?.relationship;
    final target = session.models[relation?.target];
    final rules =
        session.models[surface.placements['mapx']?.relationship?.target];
    // The domain shares a router. Each window, destination and role needs
    // its own registration and model subscription.
    final segment = Uri.encodeComponent(destination).replaceAll('.', '%2E');
    final role = side == null
        ? 'editor'
        : 'comparison${side!.name.toUpperCase()}';
    owner = SurfaceController.attached(
      router: session.router,
      dbContext: session.db,
      path: '${session.path}.$segment.$role',
      modelId: primaryModel.owner.i,
      writeQueryId: primary == null ? form?.writeQueryId : null,
      initialPanel: surface.initialPlacement,
      isActive: () => active,
      onProjection: session._observe,
      relatedMapQueryId: rules?.read,
      relatedMapModelId: rules?.owner.i,
      relatedMapOwnerKind: rules == null
          ? null
          : model.substring(0, model.length - 1),
      relatedItemsKind: child?.relationshipKey,
      relatedItemsQueryId: target?.read,
      readChildren: target == null || relation == null || relation.field == null
          ? null
          : (parent, force) => session.db.readRelated(
              queryId: target.read,
              modelId: target.owner.i,
              field: relation.field!,
              parentId: parent,
              authorized: () =>
                  session.live &&
                  owner.selectedRecordId == parent &&
                  owner.canOpenRelated,
              compatible: (d) =>
                  target.mismatch(d.meta, target.fields.keys.toSet()) == null,
              policy: force ? RelationshipPolicy.serverFirst : relation.policy,
            ),
    );
    try {
      for (final p in surface.placements.values) {
        if (p.collectionViews.isNotEmpty) {
          owner.initializeCollectionViewPreference(
            p.key,
            p.content.standard.panel.collectionView!.defaultMode,
          );
        }
      }
      ready = owner.initialize(model).then((_) async {
        if (session.live && !_disposed) {
          await owner.load();
        }
      });
    } catch (_) {
      owner.dispose();
      rethrow;
    }
  }

  final DomainPanelSession session;
  final String destination;
  final PanelSurface surface;
  final RecordPanels? _primary;
  final ComparisonSide? side;
  ComparisonPair? _pair;
  bool _disposed = false;
  bool get hasComparison => _pair != null;

  /// Allocate both registrations together. Failed setup releases only new owners.
  ComparisonPair get comparison {
    if (_disposed || _primary != null) {
      throw StateError('Invalid comparison owner.');
    }
    return _pair ??= ComparisonPair._(this);
  }

  void _dispose() {
    _disposed = true;
    _pair?._dispose();
    owner.dispose();
  }

  late final SurfaceController owner;
  late final Future<void> ready;
  String get model =>
      surface.placements['collection']!.content.definition.dataSchemaRef;
  PanelContent? get form =>
      side == null ? surface.placements['form']?.content : null;
  bool get active =>
      !_disposed &&
      session.live &&
      identical(session._active, _primary ?? this);
  final _invalid = <int>{};
  String? notice;
  bool get available =>
      _invalid.isEmpty &&
      owner.snapshot?.isStale == false &&
      owner.pendingWrite == null;
  bool _guarding = false;

  void projection(int id, bool changed, bool invalid) {
    if (invalid) {
      _invalid.add(id);
    } else {
      _invalid.remove(id);
    }
    if (changed && owner.currentVisit != null) {
      notice = 'Schema changed. Draft discarded.';
      owner.cancelEdit();
      owner.returnToInitialPanel();
    }
  }

  // Defaults are visible during creation without turning an untouched
  // field into a change in the sparse write.
  Map<String, dynamic>? get _draft {
    final draft = owner.draftRecord;
    final form = this.form;
    if (form == null || draft == null || owner.selectedRecordId != null) {
      return draft;
    }
    return Map<String, dynamic>.unmodifiable({
      for (final e in form.editors.entries) e.key: ?e.value.grant.initialValue,
      ...draft,
    });
  }

  Map<String, Object?> inputs(PanelPlacementDef placement) =>
      placement.project({
        'selectedRecordId': owner.selectedRecordId,
        'selectedRelatedId': owner.selectedRelatedId,
        'selectedMapId': owner.selectedRelatedMapId,
        'isSaving': owner.isSaving,
        if (placement.key == 'form') 'draft': _draft,
      });

  static String? _parent(String control) => switch (control) {
    'parent_table' => 'tablex',
    'parent_model' => 'modelx',
    _ => null,
  };
  Map<String, Map<Object, String>> get choices {
    final form = this.form;
    if (form == null) return const {};
    final result = <String, Map<Object, String>>{};
    for (final e in form.editors.entries) {
      final parent = _parent(e.value.control);
      if (parent != null) {
        final rows = session.db.getModelSnapshot(
          session.models[parent]!.owner.i,
        );
        result[e.key] = {
          if (rows != null && !rows.isStale)
            for (final r in rows.root.rowsByCode)
              r['i'] as Object: r['n'].toString(),
        };
      } else if (e.value.control == 'datatypex') {
        result[e.key] = session.dataTypes;
      } else if (e.value.grant.catalog case final catalog?) {
        result[e.key] = session.catalogs[catalog.group]!;
      }
    }
    return result;
  }

  Map<String, PanelIssue> get issues {
    final draft = _draft;
    final form = this.form;
    if (form == null || draft == null) return const {};
    final allowed = choices;
    final errors = <String, PanelIssue>{};
    for (final e in form.editors.entries) {
      final key = e.key;
      final value = draft[key];
      final editor = e.value;
      final type = session.models[model]!.fields[key]!.dt!;
      final invalid =
          editor.rules.any((r) => !r.accepts(value)) ||
          (value != null &&
              switch (editor.control) {
                'text' =>
                  value is! String || !PanelEditor.fitsText(type, value),
                'int64' => value is! BigInt || value.toSigned(64) != value,
                _ => editable(key) && !allowed[key]!.containsKey(value),
              });
      final problem = invalid
          ? switch (editor.control) {
              'text' => 'Enter a valid name.',
              'int64' => 'Enter a whole number in the signed 64-bit range.',
              _ => 'Select an available value.',
            }
          : editor.grant.validate?.call(draft, form);
      if (problem != null) {
        errors[key] = PanelIssue(
          code: 'field.invalid',
          scope: PanelIssueScope.field,
          placement: 'form',
          field: key,
          fallback: problem,
        );
      }
    }
    return errors;
  }

  bool editable(String key) {
    final editor = form?.editors[key];
    return editor != null &&
        (_parent(editor.control) == null || owner.selectedRecordId == null);
  }

  /// Resolve record navigation and the visible page from the same row order.
  /// The retained surface stores only the controls, never a second snapshot.
  ({CollectionPage page, List<Map<String, dynamic>> rows}) collection(
    String key,
  ) {
    final placement = surface.placements[key]!;
    final source = switch (key) {
      'collection' => owner.records,
      'related' => owner.relatedRecords,
      'mapx' => owner.relatedMaps,
      _ => throw ArgumentError.value(key, 'key'),
    };
    final query = owner.collectionQuery(key);
    final fields = placement.content.definition.fields.map(
      (field) => field.key,
    );
    final rows = query.apply(source, fields);
    return (page: CollectionPage(query, rows.length), rows: rows);
  }

  /// Null is the layout's automatic choice. Manual choices are scoped to
  /// the placement, including when another role uses the same definition.
  int? collectionViewPreference(String key) {
    final choice = owner.getCollectionViewPreference(key);
    return choice is int &&
            surface.placements[key]?.collectionViews.contains(choice) == true
        ? choice
        : null;
  }

  void changeCollectionView(String key, int? preference) {
    final allowed = surface.placements[key]?.collectionViews;
    if (!active ||
        allowed == null ||
        allowed.length < 2 ||
        (preference != null && !allowed.contains(preference))) {
      return;
    }
    owner.setCollectionViewPreference(key, preference ?? 'auto');
  }

  void changeCollection(String key, CollectionQuery query) {
    final placement = surface.placements[key];
    if (!active ||
        placement == null ||
        placement.content.definition.uix != UIX.collectionPanel) {
      return;
    }
    final field = query.sortBy;
    if (field != null &&
        !placement.content.definition.fields.any((f) => f.key == field)) {
      return;
    }
    final prior = owner.collectionQuery(key);
    if (side != null &&
        key == 'collection' &&
        (query.sortBy != prior.sortBy ||
            query.descending != prior.descending)) {
      final pair = _primary!.comparison;
      final peer = side == ComparisonSide.a ? pair.b.owner : pair.a.owner;
      final sibling = peer.collectionQuery(key);
      peer.setCollectionQuery(
        key,
        sibling
            .withSort(query.sortBy, descending: query.descending)
            .atPage(sibling.page),
        related: false,
      );
    }
    owner.setCollectionQuery(
      key,
      query,
      related: placement.relationship != null,
    );
  }

  int? _index(String action, List<Map<String, dynamic>> rows) {
    final i = rows.indexWhere((r) => r['i'] == owner.selectedRecordId);
    final target = switch (action) {
      'first' => 0,
      'previous' => i - 1,
      'next' => i + 1,
      'last' => rows.length - 1,
      _ => -1,
    };
    return target >= 0 && target < rows.length && target != i ? target : null;
  }

  /// Inspection links may only reveal their declared target in this layout.
  bool permittedInLayout(String source, String event, String layout) {
    final rule = surface.transition(source, event, layout);
    final target = _inspectionLinks[event];
    if (target != null) return source == 'inspection' && rule?.push == target;
    return rule != null || !surface.transitions.containsKey((source, event));
  }

  /// Applies the same binding and role restrictions at render and invocation.
  /// Temporary conditions such as a pending Save are handled by enabled().
  bool permits(
    String source,
    String event,
    String layout, {
    bool readOnly = false,
  }) {
    final binding = surface.placements[source]?.events[event];
    if (!active ||
        binding == null ||
        !surface.layouts.containsKey(layout) ||
        !permittedInLayout(source, event, layout)) {
      return false;
    }
    if (_primary != null &&
        !const {
          'select_row',
          'select_related',
          'select_mapx',
          'refresh',
          'refresh_related',
        }.contains(binding.action)) {
      return false;
    }
    if (readOnly &&
        const {
          'create',
          'edit',
          'save',
          'cancel',
          'update_field',
        }.contains(binding.action)) {
      return false;
    }
    if (session.isPreview && binding.action == 'save') return false;
    return session._permission?.call(this, binding) ?? true;
  }

  bool enabled(String action, {List<Map<String, dynamic>>? orderedRows}) =>
      switch (action) {
        'refresh' => !owner.isLoading && owner.pendingWrite == null,
        'refresh_related' => owner.canOpenRelated && !owner.relatedLoading,
        'open_related' || 'open_rules' =>
          available && owner.canOpenRelated && owner.currentVisit == null,
        'back' => owner.canGoBack && owner.pendingWrite == null,
        'cancel' => owner.currentVisit != null && owner.pendingWrite == null,
        'edit' =>
          form != null &&
              available &&
              owner.selectedRecordId != null &&
              owner.currentVisit == null,
        'create' => form != null && available,
        'save' =>
          available &&
              owner.hasChanges &&
              owner.conflicts.isEmpty &&
              issues.isEmpty,
        'select_row' => available,
        'update_field' => owner.currentVisit != null,
        'select_related' || 'select_mapx' => owner.canOpenRelated,
        _ =>
          _steps.contains(action) &&
              available &&
              _index(action, orderedRows ?? collection('collection').rows) !=
                  null,
      };

  Future<bool> _discard(Future<bool> Function() confirm) async {
    if (_guarding || owner.pendingWrite != null) return false;
    if (!owner.hasChanges) return true;
    final stamp = (owner.currentVisit, owner.draftRevision);
    _guarding = true;
    try {
      return await confirm() &&
          active &&
          owner.pendingWrite == null &&
          stamp == (owner.currentVisit, owner.draftRevision);
    } finally {
      _guarding = false;
    }
  }

  void _reveal(String key) {
    if (!active ||
        !surface.placements.containsKey(key) ||
        key == 'form' && owner.currentVisit == null ||
        key == owner.activePanel) {
      return;
    }
    owner.navigateToPanel(key);
  }

  Future<void> dispatch(
    PanelAction action,
    String layout,
    Future<bool> Function() confirm, {
    bool readOnly = false,
    bool Function()? stillCurrent,
  }) async {
    final revision = session.actionRevision;
    final visit = owner.currentVisit;
    final draft = owner.draftRevision;
    final selection = owner.selectedRecordId;
    bool allowed() =>
        revision == session.actionRevision &&
        identical(
          surface.placements[action.source]?.events[action.event],
          action.binding,
        ) &&
        permits(action.source, action.event, layout, readOnly: readOnly) &&
        (stillCurrent?.call() ?? true);
    bool unchanged() =>
        allowed() &&
        owner.currentVisit == visit &&
        owner.draftRevision == draft &&
        owner.selectedRecordId == selection &&
        enabled(action.name);
    if (!unchanged()) return;
    final args = action.arguments;
    final rule = surface.transition(action.source, action.event, layout);
    switch (action.name) {
      case 'update_field':
        final key = args['field'] as String;
        if (!editable(key)) return;
        var value = args['value'];
        final control = form!.editors[key]!.control;
        if (control == 'int64') {
          if (value is String) {
            try {
              value = parseFieldInput(control, value);
            } on FormatException {
              // Preserve invalid input for correction. Validation blocks Save.
            }
          } else if (value is! BigInt && value != null) {
            return;
          }
        } else if (control == 'text'
            ? value is! String
            : !choices[key]!.containsKey(value)) {
          return;
        }
        owner.updateField(key, value, owner.currentVisit!);
        return;
      case 'open_related':
      case 'open_rules':
        if (owner.activePanel != action.source) return;
        break;
      case 'select_mapx':
      case 'select_related':
        owner.selectRelatedRecord(
          args['recordId'],
          group: action.source == 'mapx'
              ? 'mapx'
              : surface.placements['related']!.relationship!.target == 'columnx'
              ? 'columns'
              : 'fields',
        );
        return;
      case 'refresh':
        await owner.load(force: true);
        return;
      case 'refresh_related':
        await owner.loadRelated(force: true);
        return;
      case 'edit':
        notice = null;
        await owner.startEdit();
      case 'create':
        if (!await _discard(confirm) || !unchanged()) return;
        try {
          for (final e in form!.editors.values) {
            if (_parent(e.control) case final parent?) {
              await session._loadLookup(session.models[parent]!.owner.i);
            }
          }
        } catch (_) {
          if (unchanged()) {
            notice = 'Could not load parent choices. Try Create again.';
            session.router.notify(owner.handle, owner);
          }
          return;
        }
        if (!unchanged()) return;
        notice = null;
        owner.returnToInitialPanel();
        owner.startCreate();
      case 'save':
        await owner.save(
          owner.draftRevision,
          onFailure: (e) {
            final id = owner.selectedRecordId;
            if (e is QueryFailure && e.accessDenied && id != null) {
              owner.retireSelection(id);
            }
          },
        );
        return;
      case 'cancel':
      case 'back':
        if (action.source == 'form') {
          if (!await _discard(confirm) || !unchanged()) return;
          owner.cancelEdit();
        }
      default:
        final result = collection('collection');
        final index = action.name == 'select_row'
            ? result.rows.indexWhere((r) => r['i'] == args['recordId'])
            : _index(action.name, result.rows);
        if (index == null || index < 0) return;
        final id = result.rows[index]['i'];
        if (id == null ||
            !await _discard(confirm) ||
            !unchanged() ||
            !owner.records.any((row) => row['i'] == id)) {
          return;
        }
        final page = index ~/ CollectionQuery.pageSize;
        if (page != result.page.query.page) {
          changeCollection('collection', result.page.query.atPage(page));
        }
        owner.returnToInitialPanel();
        owner.selectRecord(id);
        if (side == null) _reveal(rule?.push ?? 'inspection');
        return;
    }
    if (rule != null && allowed()) {
      if (rule.push == null) {
        owner.goBack();
      } else {
        _reveal(rule.push!);
      }
    }
  }
}
