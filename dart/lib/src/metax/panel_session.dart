import 'dart:async';

import 'package:jcore/data.dart';
import 'package:jcore/jux.dart';

import 'api_gateway.dart';
import 'api_models.dart';
import 'metax_input.dart' show parseFieldInput;
import 'query_service.dart';

part 'record_panels.dart';
part 'panel_routes.dart';
part 'panel_comparison.dart';

typedef DomainPanelLoader = Future<DomainPanelSession> Function(
  ApiGateway client,
  int domain,
  List<ApiModel> models,
);

/// The host grants operations and editors separately from the Workspace JSON.
typedef PanelAccess = ({
  int read,
  int? write,
  Map<String, PanelEditGrant> editors,
});

/// Host permissions may further restrict a validated binding, never add one.
typedef RecordActionPermission = bool Function(
  RecordPanels editor,
  PanelEventBinding binding,
);

/// Only catalog and model data are shared. Window-local paths also namespace
/// subscriptions, so closing a window cannot evict its peers' owners.
final class _PanelScope {
  _PanelScope(
    ApiGateway client,
    int domain,
    Map<String, PanelModelContract> models,
    this.operations,
    this.relationships, {
    this.preview = false,
  }) {
    bool live() => windows.isNotEmpty && client.selectedDomainId == domain;
    db = SessionQueryService(
      client: client,
      models: operations,
      domainId: domain,
      readOnly: {
        for (final e in models.entries)
          if (preview || e.value.write == null) e.key,
      },
      allowsDomain: (id) => live() && id == domain,
      allowsUpdate: (id, key) {
        final cached = db.getModelSnapshot(id);
        return cached != null &&
            !cached.isStale &&
            cached.root.rowsByCode.any((row) => '${row["i"]}' == '$key');
      },
      checkProjection: (model, rows) {
        if (!live()) throw StateError('Domain changed.');
        final contract = models[model.code]!;
        if (contract.mismatch(rows.meta, contract.fields.keys.toSet()) !=
            null) {
          throw const ApiProjectionMismatch(
            'Projection changed. Reopen the domain.',
          );
        }
      },
    ).createDbContext();
  }

  final List<ApiModel> operations;
  final Map<String, PanelRelationship> relationships;
  final bool preview;
  late final DbContext db;
  final router = StateRouter();
  final windows = <DomainPanelSession>{};
}

final class DomainPanelSession {
  DomainPanelSession._(
    this.client,
    this.domain,
    this.document,
    this.models,
    this.catalogs,
    this.dataTypes,
    this._scope,
    this.path,
    this._permission,
  ) {
    handle = router.register(path, this);
    _scope.windows.add(this);
    try {
      activate(document.workspace.initialDestination);
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  final _PanelScope _scope;
  final String path;
  StateRouter get router => _scope.router;
  DbContext get db => _scope.db;

  DomainPanelSession attachWindow(String name) {
    if (!live || name.isEmpty) throw StateError('Window unavailable.');
    final segment = Uri.encodeComponent(name).replaceAll('.', '%2E');
    return DomainPanelSession._(
      client,
      domain,
      document,
      models,
      catalogs,
      dataTypes,
      _scope,
      '$segment:${document.workspace.key}',
      _permission,
    );
  }

  final ApiGateway client;
  final int domain;
  final PanelWorkspace document;
  final Map<String, PanelModelContract> models;
  final Map<int, Map<Object, String>> catalogs;
  final Map<Object, String> dataTypes;
  late final StateHandle handle;
  final _open = <String, RecordPanels>{};
  final _preparing = <String, RecordPanels>{};
  final _history = <String>[];
  int _routeRevision = 0;
  ComparisonPair? _pendingComparison;
  List<String> get destinationHistory => List.unmodifiable(_history);
  bool get canGoBack => active.owner.canGoBack || _history.isNotEmpty;
  bool _closed = false, _leaving = false, _activating = false;
  bool get live => !_closed && client.selectedDomainId == domain;
  RecordPanels? _active;
  String get destination => active.destination;
  RecordPanels get active => _active!;
  Iterable<RecordPanels> get opened => _open.values;

  RecordActionPermission? _permission;
  int _actionRevision = 0;
  int get actionRevision => _actionRevision;

  /// Invalidate open callbacks even if the same grant is later restored.
  void updateActionPermissions(RecordActionPermission? permission) {
    if (!live) return;
    _permission = permission;
    _actionRevision++;
    router.notify(handle, this);
  }

  bool get isPreview => _scope.preview;
  static List<ActionXContract> get recordActions =>
      List.unmodifiable(_recordActions);

  static PanelWorkspace _resolve(
    Map<String, dynamic> json,
    Map<String, PanelModelContract> contracts,
    Map<String, PanelRelationship> relationships,
    Set<PanelCatalog> catalogs,
  ) {
    final document = PanelWorkspace.fromJson(
      json,
      models: contracts,
      catalogs: catalogs,
      relationships: relationships,
      controllers: _controllers,
      actionContracts: _recordActions,
    );
    for (final s in document.surfaces.values) {
      RecordPanels.validate(s);
    }
    return document;
  }

  /// Check a candidate against this host without registering a destination,
  /// requesting records or changing the current visit.
  PanelWorkspace validateDocument(Map<String, dynamic> json) {
    if (!live) throw StateError('Workspace closed.');
    return _resolve(json, models, _scope.relationships, _catalogs(models));
  }

  static final _controllers = {'records': _contract, 'browse': _browseContract};
  static Set<PanelCatalog> _catalogs(Map<String, PanelModelContract> models) =>
      {
        for (final c in models.values)
          for (final grant in c.editors.values) ?grant.catalog,
      };

  void validateComponents({
    required List<Map<String, dynamic>> panels,
    required List<Map<String, dynamic>> actions,
    required List<Map<String, dynamic>> surfaces,
    required Map<String, dynamic> dimensions,
  }) {
    if (!live) throw StateError('Workspace closed.');
    final resolved = PanelWorkspace.validateComponents(
      panels: panels,
      actions: actions,
      surfaces: surfaces,
      dimensions: dimensions,
      models: models,
      controllers: _controllers,
      catalogs: _catalogs(models),
      relationships: _scope.relationships,
      actionContracts: _recordActions,
    );
    for (final surface in resolved) {
      RecordPanels.validate(surface);
    }
  }

  /// Isolate preview subscriptions, navigation and drafts. No write query
  /// is registered, even when a form is present in the authored document.
  DomainPanelSession preview(Map<String, dynamic> json) {
    final candidate = validateDocument(json);
    return DomainPanelSession._(
      client,
      domain,
      candidate,
      models,
      catalogs,
      dataTypes,
      _PanelScope(
        client,
        domain,
        models,
        _scope.operations,
        _scope.relationships,
        preview: true,
      ),
      candidate.workspace.key,
      _permission,
    );
  }

  static Future<DomainPanelSession> bind({
    required ApiGateway client,
    required int domain,
    required List<ApiModel> models,
    required Map<String, dynamic> json,
    required Map<String, PanelAccess> access,
    required Map<String, PanelRelationship> relationships,
  }) async {
    if (client.selectedDomainId != domain) {
      throw StateError('Confirm domain first.');
    }
    final permitted = <ApiModel>[];
    for (final e in access.entries) {
      final model = models.where((m) => m.code == e.key).singleOrNull;
      if (model == null ||
          model.readQueryId != e.value.read ||
          e.value.write != null && model.registeredWrite != e.value.write) {
        throw FormatException('Unavailable operation for ${e.key}.');
      }
      permitted.add(model);
    }
    final contracts = Map.fromEntries(
      await Future.wait(
        permitted.map((model) async {
          final grant = access[model.code]!;
          final projection = await client.panelProjection(
            model,
            editors: grant.editors.keys.toSet(),
          );
          return MapEntry(
            model.code,
            PanelModelContract(
              owner: projection.first,
              projection: projection,
              read: grant.read,
              write: grant.write,
              editors: grant.editors,
              allowStandalone: grant.write != null,
            ),
          );
        }),
      ),
    );
    final catalogs = _catalogs(contracts);
    final document = _resolve(json, contracts, relationships, catalogs);
    final choices = Map.fromEntries(
      await Future.wait(
        catalogs.map((source) async {
          final types = await client.getTypeXCatalog(group: source.group);
          return MapEntry(
            source.group,
            Map<Object, String>.unmodifiable({
              for (final t in types)
                if (t.isActive && t.group == source.group)
                  BigInt.from(t.id): t.name,
            }),
          );
        }),
      ),
    );
    final dt = <Object, String>{
      for (final id in await client.getDataTypeIds())
        BigInt.from(id): id.toString(),
    };
    if (client.selectedDomainId != domain) throw StateError('Domain changed.');
    return DomainPanelSession._(
      client,
      domain,
      document,
      Map.unmodifiable(contracts),
      Map.unmodifiable(choices),
      Map.unmodifiable(dt),
      _PanelScope(
        client,
        domain,
        contracts,
        permitted,
        Map.unmodifiable(relationships),
      ),
      document.workspace.key,
      null,
    );
  }

  /// Prepare the registration before publishing a new destination. Collection
  /// reads run afterwards and report failures on their own Panel.
  bool activate(String key) {
    if (!live || _leaving || _activating) return false;
    _cancelRoutes();
    final previous = _active?.destination;
    if (previous == key) return true;
    _activating = true;
    try {
      if (!_switchDestination(key)) return false;
      if (previous != null) _history.add(previous);
    } finally {
      _activating = false;
    }
    _actionRevision++;
    router.notify(handle, this);
    return true;
  }

  bool _switchDestination(String key) {
    final retained = _open[key];
    late final RecordPanels editor;
    if (retained == null) {
      final d = document.workspace.destinations
          .where((d) => d.id == key)
          .singleOrNull;
      if (d == null) return false;
      try {
        editor = RecordPanels._(this, key, document.surfaces[d.viewKey]!);
      } on StateError {
        if (_active == null) rethrow;
        return false;
      }
      if (!live || _leaving) {
        editor._dispose();
        return false;
      }
      _open[key] = editor;
    } else {
      editor = retained;
    }
    _active = editor;
    if (retained != null) {
      editor.owner.resume();
      editor._pair?.resume();
    }
    if (editor.model == 'tablex') unawaited(loadTableColumnCounts());
    return true;
  }

  /// Evict a retained editor without discarding work or removing the current
  /// destination. Leaving the entire session goes through mayLeave instead.
  bool releaseDestination(String key) {
    final editor = _open[key];
    if (!live ||
        _leaving ||
        _activating ||
        editor == null ||
        editor == _active ||
        editor.owner.hasChanges ||
        editor.owner.pendingWrite != null) {
      return false;
    }
    _history.removeWhere((value) => value == key);
    _open.remove(key);
    editor._dispose();
    router.notify(handle, this);
    return true;
  }

  final _signatures = <int, List<(int, String, int, int, int?)>>{};
  void _observe(int id, DataModel? rows) {
    if (!live) return;
    final prior = _signatures[id];
    final signature = rows == null
        ? null
        : [for (final f in rows.meta) (f.i, f.c, f.t, f.p, f.dt)];
    if (signature != null) _signatures[id] = signature;
    final changed =
        signature == null ||
        prior != null &&
            (prior.length != signature.length ||
                prior.indexed.any((entry) => signature[entry.$1] != entry.$2));
    for (final editor in _open.values) {
      if (editor.surface.placements.values.any(
        (p) => models[p.content.definition.dataSchemaRef]!.owner.i == id,
      )) {
        editor.projection(id, changed, signature == null);
        for (final side in editor._pair?.sides ?? const <RecordPanels>[]) {
          side.projection(id, changed, signature == null);
        }
      }
    }
  }

  final _lookups = <int, ModelCacheSubscription>{};
  ModelCacheSubscription? _tableColumnCountsSubscription;
  Map<String, int>? _tableColumnCounts;
  Future<void>? _tableColumnCountsPending;
  bool _tableColumnCountsLoading = false;
  bool _tableColumnCountsReloadRequested = false;

  Map<String, int>? get tableColumnCounts => _tableColumnCounts;
  bool get tableColumnCountsLoading => _tableColumnCountsLoading;

  void _watchTableColumnCounts() {
    final columnModel = models['columnx'];
    if (columnModel == null || _tableColumnCountsSubscription != null) return;
    _tableColumnCountsSubscription = db.subscribeModel(
      modelId: columnModel.owner.i,
      uxId: document.workspace.key,
      instanceId: '$path.$domain',
      dataSource: 'table-card-column-counts',
      onChanged: (snapshot) {
        if (!live) {
          return;
        }
        if (snapshot == null ||
            snapshot.isStale ||
            !snapshot.root.isSuccess ||
            snapshot.root.pagination != null) {
          final hadCounts = _tableColumnCounts != null;
          _tableColumnCounts = null;
          _tableColumnCountsReloadRequested =
              snapshot?.isStale == true && _tableColumnCountsLoading;
          if (hadCounts) router.notify(handle, this);
          if (snapshot?.isStale == true &&
              _tableColumnCountsSubscription != null &&
              !_tableColumnCountsLoading) {
            unawaited(loadTableColumnCounts());
          }
          return;
        }
        // A background refresh can change the schema of a retained TableX
        // edit even when the ColumnX destination has never been opened.
        _observe(columnModel.owner.i, snapshot.root);
        _tableColumnCountsReloadRequested = false;
        _publishTableColumnCounts(_countColumns(snapshot.root));
      },
    );
  }

  Map<String, int> _countColumns(DataModel rows) {
    final counts = <String, int>{};
    final parentIndex = rows.columnIndexByCode('txi');
    if (parentIndex < 0) {
      throw const FormatException('ColumnX projection is missing txi.');
    }
    for (final row in rows.data) {
      final parent = row[parentIndex];
      if (parent != null) {
        counts.update('$parent', (count) => count + 1, ifAbsent: () => 1);
      }
    }
    return Map.unmodifiable(counts);
  }

  void _publishTableColumnCounts(Map<String, int> counts) {
    final changed =
        _tableColumnCounts == null ||
        _tableColumnCounts!.length != counts.length ||
        counts.entries.any(
          (entry) => _tableColumnCounts![entry.key] != entry.value,
        );
    _tableColumnCounts = counts;
    _tableColumnCountsLoading = false;
    // A synchronous cache hit is part of the activation notification.
    if (changed && !_activating) router.notify(handle, this);
  }

  Future<void> loadTableColumnCounts() {
    if (!live || !models.containsKey('columnx')) return Future.value();
    final modelId = models['columnx']!.owner.i;
    final pending = _tableColumnCountsPending;
    if (pending != null) return pending;
    // subscribeModel publishes a cached snapshot synchronously, and publishes
    // every successful refresh before its Future completes. Group rows once.
    _watchTableColumnCounts();
    if (_tableColumnCounts != null) return Future.value();
    _tableColumnCountsLoading = true;
    if (!_activating) router.notify(handle, this);
    final future = () async {
      try {
        await db.refreshModel(modelId);
      } catch (error) {
        if (live && error is ProjectionMismatch) _observe(modelId, null);
      } finally {
        _tableColumnCountsPending = null;
        if (_tableColumnCountsLoading && live) {
          _tableColumnCountsLoading = false;
          router.notify(handle, this);
        }
        if (_tableColumnCountsReloadRequested && live) {
          _tableColumnCountsReloadRequested = false;
          unawaited(loadTableColumnCounts());
        }
      }
    }();
    _tableColumnCountsPending = future;
    return future;
  }

  Future<void> _loadLookup(int id) async {
    _lookups.putIfAbsent(
      id,
      () => db.subscribeModel(
        modelId: id,
        uxId: 'parent',
        instanceId: '$path.parent.$id',
        dataSource: 'lookup',
        onChanged: (snapshot) {
          if (snapshot != null && !snapshot.isStale) {
            _observe(id, snapshot.root);
          }
        },
      ),
    );
    if (db.getModelSnapshot(id)?.isStale != false) await db.refreshModel(id);
  }

  /// Capture every retained visit, including editors parked behind Compare.
  bool Function() captureGuard() {
    final guards = {
      for (final e in opened) e: (e.owner.currentVisit, e.owner.draftRevision),
    };
    final revision = actionRevision;
    return () =>
        live &&
        revision == actionRevision &&
        guards.length == _open.length &&
        guards.entries.every(
          (e) =>
              !e.key._disposed &&
              e.key.owner.pendingWrite == null &&
              (e.key.owner.currentVisit, e.key.owner.draftRevision) == e.value,
        );
  }

  Future<bool> mayLeave(Future<bool> Function()? confirm) =>
      mayLeaveAll([this], confirm);

  static Future<bool> mayLeaveAll(
    Iterable<DomainPanelSession> windows,
    Future<bool> Function()? confirm,
  ) async {
    final all = windows.toList();
    if (all.any((s) => !s.live || s._leaving || s._activating)) return false;
    for (final s in all) {
      s._cancelRoutes();
      s._leaving = true;
    }
    try {
      final editors = [for (final s in all) ...s.opened];
      final pending = {for (final e in editors) e: ?e.owner.pendingWrite};
      if (pending.isNotEmpty) {
        final outcomes = await Future.wait(pending.values);
        final failed = outcomes.indexOf(false);
        if (failed >= 0) {
          final editor = pending.keys.elementAt(failed);
          final s = editor.session;
          if (s.live && !editor._disposed) {
            s._active = editor;
            s._actionRevision++;
            editor.notice = 'Save failed. The workspace is still open.';
            s.router.notify(s.handle, s);
          }
          return false;
        }
      }
      if (all.any((s) => !s.live) ||
          editors.any((e) => e.owner.pendingWrite != null)) {
        return false;
      }
      final guards = [for (final s in all) s.captureGuard()];
      if (editors.any((e) => e.owner.hasChanges) &&
          (confirm == null || !await confirm())) {
        return false;
      }
      return guards.every((valid) => valid());
    } finally {
      for (final s in all) {
        s._leaving = false;
      }
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _cancelRoutes();
    _history.clear();
    for (final editor in opened) {
      editor._dispose();
    }
    _open.clear();
    _active = null;
    for (final sub in _lookups.values) {
      sub.close();
    }
    _lookups.clear();
    _tableColumnCountsSubscription?.close();
    _tableColumnCountsSubscription = null;
    router.release(handle);
    _scope.windows.remove(this);
    if (_scope.windows.isEmpty) db.clear();
  }
}
