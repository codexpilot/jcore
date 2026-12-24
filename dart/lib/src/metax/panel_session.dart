import 'dart:async';

import 'package:jcore/data.dart';
import 'package:jcore/jux.dart';

import 'api_gateway.dart';
import 'api_models.dart';
import 'query_service.dart';

part 'record_panels.dart';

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

/// A domain owns one cache and router. Destinations are opened lazily and
/// retained when another Surface is shown.
final class DomainPanelSession {
  DomainPanelSession._(
    this.client,
    this.domain,
    this.document,
    this.models,
    this.catalogs,
    this.dataTypes,
    List<ApiModel> operations,
  ) {
    db = SessionQueryService(
      client: client,
      models: operations,
      domainId: domain,
      readOnly: {
        for (final e in models.entries)
          if (e.value.write == null) e.key,
      },
      allowsDomain: (id) => live && id == domain,
      allowsUpdate: (id, key) {
        final cached = db.getModelSnapshot(id);
        return cached != null &&
            !cached.isStale &&
            cached.root.rowsByCode.any((row) => '${row["i"]}' == '$key');
      },
      checkProjection: _checkProjection,
    ).createDbContext();
    handle = router.register(document.workspace.key, this);
    activate(document.workspace.initialDestination);
  }

  final ApiGateway client;
  final int domain;
  final PanelWorkspace document;
  final Map<String, PanelModelContract> models;
  final Map<int, Map<Object, String>> catalogs;
  final Map<Object, String> dataTypes;
  final router = StateRouter();
  late final StateHandle handle;
  late final DbContext db;
  final _open = <String, RecordPanels>{};
  bool _closed = false, _leaving = false;
  bool get live => !_closed && client.selectedDomainId == domain;
  late String _destination;
  String get destination => _destination;
  RecordPanels get active => _open[_destination]!;
  Iterable<RecordPanels> get opened => _open.values;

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
    final catalogs = {
      for (final c in contracts.values)
        for (final grant in c.editors.values) ?grant.catalog,
    };
    final document = PanelWorkspace.fromJson(
      json,
      models: contracts,
      catalogs: catalogs,
      relationships: relationships,
      controllers: {'records': _contract},
    );
    for (final s in document.surfaces.values) {
      RecordPanels.validate(s);
    }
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
      permitted,
    );
  }

  void activate(String key) {
    if (!live || _leaving) return;
    final d = document.workspace.destinations.singleWhere((d) => d.id == key);
    _destination = key;
    final editor = _open[key];
    if (editor == null) {
      _open[key] = RecordPanels._(this, document.surfaces[d.viewKey]!);
    } else {
      editor.owner.resume();
    }
    router.notify(handle, this);
  }

  void _checkProjection(ApiModel model, DataModel rows) {
    if (!live) throw StateError('Domain changed.');
    final contract = models[model.code]!;
    if (contract.mismatch(rows.meta, contract.fields.keys.toSet()) != null) {
      throw const ApiProjectionMismatch(
        'Projection changed. Reopen the domain.',
      );
    }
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
      }
    }
  }

  final _lookups = <int, ModelCacheSubscription>{};
  Future<void> _loadLookup(int id) async {
    _lookups.putIfAbsent(
      id,
      () => db.subscribeModel(
        modelId: id,
        uxId: 'parent',
        instanceId: 'parent.$id',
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

  Future<bool> mayLeave(Future<bool> Function()? confirm) async {
    if (!live || _leaving) return false;
    _leaving = true;
    try {
      final owners = [for (final e in opened) e.owner];
      final pending = {
        for (final e in _open.entries) e.key: ?e.value.owner.pendingWrite,
      };
      if (pending.isNotEmpty) {
        final outcomes = await Future.wait(pending.values);
        final failed = outcomes.indexOf(false);
        if (failed >= 0 && live) {
          _destination = pending.keys.elementAt(failed);
          active.notice = 'Save failed. The workspace is still open.';
          router.notify(handle, this);
          return false;
        }
      }
      if (!live || owners.any((o) => o.pendingWrite != null)) return false;
      final guards = [
        for (final o in owners) (o.currentVisit, o.draftRevision),
      ];
      if (owners.any((o) => o.hasChanges) &&
          (confirm == null || !await confirm())) {
        return false;
      }
      return live &&
          owners.indexed.every(
            (e) =>
                e.$2.pendingWrite == null &&
                guards[e.$1] == (e.$2.currentVisit, e.$2.draftRevision),
          );
    } finally {
      _leaving = false;
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    for (final editor in opened) {
      editor.owner.dispose();
    }
    _open.clear();
    for (final sub in _lookups.values) {
      sub.close();
    }
    _lookups.clear();
    router.release(handle);
    db.clear();
  }
}
