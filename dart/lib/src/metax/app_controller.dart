import 'package:jcore/data.dart' show DbContext;
import 'package:jcore/jux.dart';

import 'api_gateway.dart';
import 'panel_session.dart';
import 'metax_input.dart';
import 'api_models.dart';
import 'workspace_schema.dart';
import 'query_service.dart';
import 'workspace_data.dart';

/// The unit of isolation for shared routers, caches and window attachments.
enum WorkspaceScope { channel, domain }

enum JuxAppStage {
  ready,
  signingIn,
  syncing,
  syncFailed,
  selectingScope,
  active,
  signingOut,
}

/// The bootstrap owner survives sign-in, retry, data-scope teardown and sign-out.
/// The native app provides the gateway and owns its transport lifetime.
final class JuxAppController {
  JuxAppController({
    required this.appId,
    required this.client,
    this.validateSchema,
    this.panelLoader,
    this.scope = WorkspaceScope.channel,
  }) {
    handle = router.register(appId, this);
  }

  final void Function(WorkspaceSchema)? validateSchema;
  final WorkspaceScope scope;
  final DomainPanelLoader? panelLoader;
  List<ApiModel>? _models;

  /// Registered operations for the current authenticated panel host.
  List<ApiModel> get panelModels => List.unmodifiable(_models ?? const []);
  final _panelWindows = <String, DomainPanelSession>{};
  Map<String, DomainPanelSession> get panelWindows =>
      Map.unmodifiable(_panelWindows);
  DomainPanelSession? get panels => panelWindow();
  DomainPanelSession? panelWindow([String name = 'main']) =>
      _panelWindows[name];
  String? domainName(int id) => _data?._domainsById[id]?.name;
  String? _picking;
  bool Function()? _pickerGuard;
  bool _changing = false;
  bool get switchingDomain => _picking != null;
  final String appId;
  final ApiGateway client;
  final router = StateRouter();
  late final StateHandle handle;
  JuxAppStage _stage = JuxAppStage.ready;
  String? _error;
  final _windows = <String, JuxWindow>{};
  final _scopes = <int, _Scope>{};
  JuxSessionData? _data;
  ({ApiModel model, Map<String, ApiModel> models, WorkspaceSchema ux})?
  _catalog;
  bool _disposed = false;
  int _generation = 0;

  JuxAppStage get stage => _stage;
  String? get error => _error;
  JuxSessionData? get data => _data;
  String? get selectedDomainName =>
      _data?._domainsById[client.selectedDomainId]?.name;
  JuxWindow? window([String id = 'main']) => _windows[id];
  int? get channelId => window()?.channelId;
  WorkspaceController? get workspace => window()?.workspace;

  void _publish(JuxAppStage stage, [String? error]) {
    if (_disposed) return;
    _stage = stage;
    _error = error;
    router.notify(handle, this);
  }

  Future<void> signIn(
    String username,
    String password, {
    String? endpoint,
  }) async {
    if (_disposed || stage != JuxAppStage.ready) return;
    _publish(JuxAppStage.signingIn);
    try {
      if (endpoint != null) client.setEndpoint(endpoint);
      await client.authenticate(username, password);
    } catch (error) {
      _publish(JuxAppStage.ready, 'Sign in failed. $error');
      return;
    }
    if (!_disposed) await _sync();
  }

  Future<void> retry() async {
    if (!_disposed && stage == JuxAppStage.syncFailed) await _sync();
  }

  Future<void> _sync() async {
    final generation = ++_generation;
    _publish(JuxAppStage.syncing);
    try {
      if (panelLoader != null) {
        if (scope != WorkspaceScope.domain) {
          throw StateError('Domain required.');
        }
        final models = await client.syncModels();
        if (_disposed || generation != _generation) return;
        _models = models;
      } else {
        final catalog = await client.syncWorkspace();
        if (_disposed || generation != _generation) return;
        validateSchema?.call(catalog.ux);
        _catalog = catalog;
      }
      _data = JuxSessionData._(client);
      _publish(JuxAppStage.selectingScope);
    } catch (error) {
      if (generation == _generation) {
        _publish(JuxAppStage.syncFailed, 'Could not sync schemas. $error');
      }
    }
  }

  void selectChannel(int id) {
    if (scope == WorkspaceScope.channel) _select(id);
  }

  Future<void> selectDomain(int id) async {
    if (scope == WorkspaceScope.domain) await _select(id);
  }

  Future<void> _select(int id) async {
    if (_disposed || stage != JuxAppStage.selectingScope) return;
    if (panelLoader != null) {
      final name = _picking ?? 'main';
      final previous = _panelWindows[name];
      if (_changing) return;
      final success = await _setPanelWindow(name, id, approved: _pickerGuard);
      if (_disposed ||
          stage != JuxAppStage.selectingScope ||
          _picking != null && name != _picking) {
        return;
      }
      _picking = null;
      _pickerGuard = null;
      if (!success && previous == null) {
        _publish(JuxAppStage.syncFailed, _error ?? 'Could not open workspace.');
      } else {
        _publish(
          JuxAppStage.active,
          success ? null : 'Could not switch domain. The original workspace is still open.',
        );
      }
      return;
    }
    final generation = ++_generation;
    try {
      if (scope == WorkspaceScope.domain) {
        await client.selectDomain(id);
        if (_disposed || generation != _generation) return;
      }
      _attach('main', id);
      _publish(JuxAppStage.active);
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _detach();
      _publish(JuxAppStage.syncFailed, 'Could not open workspace. $error');
    }
  }

  bool _allows(int id) => scope == WorkspaceScope.channel
      ? _data!.allows(id)
      : _data!._domainsById.containsKey(id);

  void _attach(String name, int scopeId) {
    final catalog = _catalog!;
    final schema = catalog.ux;
    final session = _data!;
    if (name.isEmpty || !_allows(scopeId)) {
      throw StateError('Unavailable window or workspace scope.');
    }
    final domain = scope == WorkspaceScope.domain
        ? session._domainsById[scopeId]
        : null;
    final channel = domain?.parent ?? scopeId;
    final owner =
        _scopes[scopeId] ??
        _Scope(
          client: client,
          models: catalog.models.values,
          domainId: domain?.id,
          allowsDomain: (id) => domain == null
              ? session._allowsDomain(channel, id)
              : !session._closed &&
                    id == domain.id &&
                    client.selectedDomainId == id &&
                    session._domainsById[id]?.parent == channel,
        );
    // Encode instance names separately from the definition path.
    String segment(String value) =>
        Uri.encodeComponent(value).replaceAll('.', '%2E');
    final workspace = WorkspaceController(
      router: owner.router,
      dbContext: owner.db,
      path:
          '${segment(name)}:${segment(appId)}.${segment(schema.workspace.key)}',
      workspace: schema.workspace,
      surfaces: schema.surfaces,
      panels: schema.panels,
      sources: {
        for (final entry in catalog.models.entries)
          entry.key: (
            modelId: entry.value.id,
            writeQueryId: entry.value.writeQueryId,
          ),
      },
      dimensionSets: schema.dimensionSets,
    );
    _release(name);
    _scopes[scopeId] = owner;
    _windows[name] = JuxWindow._(channel, domain, workspace, session);
  }

  void _release(String name) {
    final window = _windows.remove(name);
    if (window == null) return;
    window._closed = true;
    window.workspace.dispose();
    if (!_windows.values.any((other) => other._scopeId == window._scopeId)) {
      _scopes.remove(window._scopeId)!.close();
    }
  }

  /// A null scopeId closes a window. Prepare the replacement before releasing
  /// the old binding. Concurrent edits or session changes cancel the decision.
  Future<bool> setWindow(
    String name,
    int? scopeId, {
    Future<bool> Function()? confirmDiscard,
  }) async {
    if (panelLoader != null) {
      if (_disposed || stage != JuxAppStage.active) return false;
      final ok = await _setPanelWindow(name, scopeId, confirm: confirmDiscard);
      if (ok) {
        _publish(
          _panelWindows.isEmpty
              ? JuxAppStage.selectingScope
              : JuxAppStage.active,
        );
      }
      return ok;
    }
    if (_disposed ||
        _catalog == null ||
        name.isEmpty ||
        (scopeId != null && !_allows(scopeId))) {
      return false;
    }
    final old = _windows[name];
    final sameWindowScope = old?._scopeId == scopeId;
    final needsSelection =
        scopeId != null &&
        scope == WorkspaceScope.domain &&
        client.selectedDomainId != scopeId;
    if (sameWindowScope && !needsSelection) return true;
    if (old != null && !sameWindowScope) {
      final workspace = old.workspace;
      if (workspace.isSaving) return false;
      if (workspace.hasChanges &&
          (confirmDiscard == null ||
              !await workspace.confirmDiscardAll(confirmDiscard))) {
        return false;
      }
      if (old != _windows[name]) return false;
    }
    if (scopeId == null) {
      _release(name);
    } else {
      // Direct window changes must confirm the same server scope as the picker.
      if (needsSelection) {
        final previous = client.selectedDomainId;
        final unchanged = old?.workspace.captureGuard();
        final generation = _generation;
        try {
          await client.selectDomain(scopeId);
          if (_disposed || generation != _generation || old != _windows[name]) {
            return false;
          }
          if (unchanged != null && !unchanged()) {
            if (previous != null) await client.selectDomain(previous);
            return false;
          }
        } on ApiException {
          return false;
        }
      }
      if (!sameWindowScope) _attach(name, scopeId);
    }
    _publish(
      window() == null ? JuxAppStage.selectingScope : JuxAppStage.active,
    );
    return true;
  }

  /// A replacement starts as a detached Workspace. The previous attachment
  /// remains addressable and editable until the new domain and loader succeed.
  Future<bool> _setPanelWindow(
    String name,
    int? domain, {
    Future<bool> Function()? confirm,
    bool Function()? approved,
  }) async {
    if (_disposed ||
        _changing ||
        name.isEmpty ||
        _models == null ||
        (domain != null && !_allows(domain))) {
      return false;
    }
    final old = _panelWindows[name];
    if (old?.domain == domain) return approved?.call() ?? true;
    final generation = _generation;
    bool current() =>
        !_disposed && generation == _generation && _panelWindows[name] == old;
    _changing = true;
    DomainPanelSession? candidate;
    try {
      if (old != null && approved == null && !await old.mayLeave(confirm)) {
        return false;
      }
      if (!current()) return false;
      final guard = approved ?? old?.captureGuard();
      if (guard != null && !guard()) return false;
      if (domain == null) {
        _panelWindows.remove(name)?.dispose();
        return true;
      }
      final peer = _panelWindows.values
          .where((w) => w.domain == domain)
          .firstOrNull;
      if (peer != null) {
        await peer.client.restorePanelDomain();
        if (!current()) return false;
        candidate = peer.attachWindow(name);
      } else {
        final scoped = await client.preparePanelDomain(domain);
        if (!current()) return false;
        candidate = await panelLoader!(scoped, domain, _models!);
      }
      if (_panelWindows.isNotEmpty) {
        await candidate.active.ready;
        if (!candidate.active.available ||
            candidate.active.owner.loadError != null) {
          throw StateError('The destination could not load.');
        }
      }
      if (!current() ||
          !_allows(domain) ||
          !candidate.live ||
          candidate.domain != domain ||
          guard != null && !guard()) {
        return false;
      }
      if (name == 'main') client.adoptPanelDomain(candidate.client);
      _panelWindows[name] = candidate;
      candidate = null;
      old?.dispose();
      return true;
    } catch (error) {
      if (current()) _error = 'Could not open workspace. $error';
      return false;
    } finally {
      candidate?.dispose();
      try {
        if (current() && old != null && old.live) {
          await old.client.restorePanelDomain();
        }
      } on Exception {
        // The gate requires fresh server confirmation on the next request.
        _error = 'Could not reconnect to the original domain.';
      } finally {
        _changing = false;
      }
    }
  }

  Future<void> changeDomain({
    String name = 'main',
    Future<bool> Function()? confirmDiscard,
  }) async {
    final session = _panelWindows[name];
    if (_disposed ||
        _changing ||
        session == null ||
        stage != JuxAppStage.active ||
        !await session.mayLeave(confirmDiscard) ||
        _disposed ||
        _panelWindows[name] != session) {
      return;
    }
    _picking = name;
    _pickerGuard = session.captureGuard();
    _publish(JuxAppStage.selectingScope);
  }

  void cancelDomainChange() {
    if (_picking == null || _disposed) return;
    _generation++;
    _picking = null;
    _pickerGuard = null;
    _publish(JuxAppStage.active);
  }

  Future<bool> mayClosePanels(Future<bool> Function()? confirm) async {
    if (_changing) return false;
    final before = Map.of(_panelWindows);
    return await DomainPanelSession.mayLeaveAll(before.values, confirm) &&
        !_disposed &&
        _panelWindows.length == before.length &&
        before.entries.every((e) => _panelWindows[e.key] == e.value);
  }

  Future<void> signOut({Future<bool> Function()? confirmDiscard}) async {
    if (_disposed ||
        (stage != JuxAppStage.syncFailed &&
            stage != JuxAppStage.syncing &&
            _catalog == null &&
            _models == null)) {
      return;
    }
    if (_panelWindows.isNotEmpty && !await mayClosePanels(confirmDiscard)) {
      return;
    }
    final owners = _windows.values.map((w) => w.workspace);
    if (owners.any((w) => w.isSaving)) {
      return;
    }
    if (owners.any((w) => w.hasChanges)) {
      final guards = [for (final w in owners) w.captureGuard()];
      if (confirmDiscard == null ||
          !await confirmDiscard() ||
          _disposed ||
          guards.length != _windows.length ||
          !guards.every((guard) => guard())) {
        return;
      }
    }
    _detach();
    _publish(JuxAppStage.signingOut);
    try {
      await client.signOut();
      _publish(JuxAppStage.ready);
    } catch (error) {
      _publish(JuxAppStage.ready, 'Could not end the AIXHub session. $error');
    }
  }

  void _detach() {
    _generation++;
    for (final name in _windows.keys.toList()) {
      _release(name);
    }
    _data?._closed = true;
    _data = null;
    _catalog = null;
    _models = null;
    for (final session in _panelWindows.values) {
      session.dispose();
    }
    _panelWindows.clear();
    _picking = null;
    _pickerGuard = null;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _detach();
    router.release(handle);
  }
}

final class _Scope {
  _Scope({
    required ApiGateway client,
    required Iterable<ApiModel> models,
    required int? domainId,
    required bool Function(int) allowsDomain,
  }) {
    db = SessionQueryService(
      client: client,
      models: models,
      domainId: domainId,
      allowsDomain: (id) => !_closed && allowsDomain(id),
      allowsUpdate: domainId == null
          ? null
          : (model, id) {
              final rows = db.getCachedModel(model);
              if (rows == null) return false;
              final column = rows.columnIndexByCode('i');
              return column >= 0 &&
                  rows.data.any(
                    (row) => row[column].toString() == id.toString(),
                  );
            },
    ).createDbContext();
  }

  late final DbContext db;
  bool _closed = false;

  void close() {
    _closed = true;
    db.clear();
  }

  final router = StateRouter();
}

/// Coalesce concurrent readers, including retries. A failed reload leaves the
/// last successful snapshot intact and releases the pending request.
final class _CatalogRead<T> {
  List<T>? _value;
  Future<List<T>>? _pending;

  Future<List<T>> read(Future<List<T>> Function() load, bool refresh) {
    final pending = _pending;
    if (pending != null) return pending;
    final cached = _value;
    if (!refresh && cached != null) return Future.value(cached);
    return _pending = Future.sync(load)
        .then((rows) => _value = List<T>.unmodifiable(rows))
        .whenComplete(() => _pending = null);
  }
}

/// One signed-in session owns the domain list and one catalog per TypeX group.
final class JuxSessionData implements IDomainSource {
  JuxSessionData._(this._client);
  final ApiGateway _client;
  bool _closed = false;
  final _domains = _CatalogRead<DomainXEntry>();
  final _types = <int, _CatalogRead<TypeXEntry>>{};
  Set<int> _channels = {};
  Map<int, DomainXEntry> _domainsById = {};
  Map<int, Set<int>> _domainIds = {};

  bool allows(int channel) => !_closed && _channels.contains(channel);

  bool _allowsDomain(int channel, int id) =>
      allows(channel) && (_domainIds[channel]?.contains(id) ?? false);

  void _check() {
    if (_closed) throw StateError('Session ended.');
  }

  @override
  Future<List<DomainXEntry>> getDomains({bool refresh = false}) async {
    _check();
    final entries = await _domains.read(_loadDomains, refresh);
    _check();
    return entries;
  }

  Future<List<DomainXEntry>> _loadDomains() async {
    final entries = (await _client.getDomains())
        .where((e) => e.active == 1)
        .toList();
    _check();
    final channels = <int>{};
    final ids = <int, Set<int>>{};
    final seen = <int>{};
    for (final domain in entries) {
      if (!seen.add(domain.id)) {
        throw const ApiException('Duplicate domain ID in the catalog.');
      }
      if (matchesDomain(domain, DomainSelectorMode.framework, null)) {
        channels.add(domain.id);
      }
      (ids[domain.parent] ??= {}).add(domain.id);
    }
    _domainsById = {
      for (final entry in entries)
        if (matchesDomain(entry, DomainSelectorMode.templateAndSolution, null))
          entry.id: entry,
    };
    _channels = channels;
    _domainIds = ids;
    return entries;
  }

  Future<List<TypeXEntry>> _getTypes(int group, bool refresh) {
    final catalog = _types.putIfAbsent(group, _CatalogRead<TypeXEntry>.new);
    return catalog.read(() async {
      final entries = await _client.getTypeXCatalog(group: group);
      _check();
      final active = entries
          .where((e) => e.isActive && e.group == group)
          .toList();
      if (active.map((e) => e.id).toSet().length != active.length) {
        throw const ApiException('Duplicate type ID in the catalog.');
      }
      return active;
    }, refresh);
  }
}

final class JuxWindow implements IWorkspaceData, IAuthoringLookups {
  JuxWindow._(this.channelId, this.domain, this.workspace, this._session);
  final DomainXEntry? domain;
  int get _scopeId => domain?.id ?? channelId;
  final int channelId;
  final WorkspaceController workspace;
  final JuxSessionData _session;
  bool _closed = false;

  void _check() {
    if (_closed || _session._closed) throw StateError('Window closed.');
  }

  @override
  Future<List<DomainXEntry>> getDomains({bool refresh = false}) async {
    _check();
    final domains = await _session.getDomains(refresh: refresh);
    _check();
    return List.unmodifiable(
      domains.where(
        (entry) =>
            entry.parent == channelId &&
            (domain == null
                ? _session._allowsDomain(channelId, entry.id)
                : entry.id == domain!.id),
      ),
    );
  }

  @override
  Future<List<TypeXEntry>> getTypeXCatalog({
    required int group,
    bool refresh = false,
  }) async {
    _check();
    final types = await _session._getTypes(group, refresh);
    _check();
    return types;
  }

  @override
  Future<List<int>> getDataTypeIds() async {
    _check();
    final ids = await _session._client.getDataTypeIds();
    _check();
    return ids;
  }

  @override
  Future<List<({Object id, String name})>> getParentChoices(
    String kind, {
    Object? excludeId,
  }) async {
    _check();
    final query = switch (kind) {
      'model' => 207,
      'table' => 203,
      'query' => 211,
      _ => throw ArgumentError.value(kind, 'kind'),
    };
    final result = await workspace.dbContext.executeQuery(
      queryId: query,
      op: {
        'active_only': true,
        if (kind == 'query' || domain == null) 'limit': 2147483647,
      },
      cache: false,
    );
    _check();
    if (!result.isSuccess) {
      throw const FormatException('Parent lookup is unavailable.');
    }
    final records = result.rowsByCode;
    final byId = {for (final row in records) '${row['i']}': row};
    bool reachesOwner(Map<String, dynamic> row, Set<String> visited) {
      final id = '${row['i']}';
      if (id == '$excludeId') return true;
      if (!visited.add(id)) return false;
      final parents = row['ps'];
      if (parents is! Iterable) return false;
      for (final parent in parents) {
        final ancestor = byId['$parent'];
        if (ancestor != null && reachesOwner(ancestor, visited)) return true;
      }
      return false;
    }

    return List.unmodifiable([
      for (final row in records)
        if (row['i'] != null &&
            row['n'] is String &&
            (row['a'] == true || row['a'] == 1 || row['a'] == BigInt.one) &&
            (domain == null || '${row['dxi']}' == '${domain!.id}') &&
            (excludeId == null ||
                kind != 'model' ||
                !reachesOwner(row, <String>{})))
          (id: row['i'] as Object, name: row['n'] as String),
    ]);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    _check();
    await _session._client.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
    _check();
  }

  @override
  Future<RelatedLabels> resolveRelatedLabels({
    required RelatedSourceDef source,
    required Map<String, dynamic> selectedRecord,
    required int channelId,
  }) async {
    _check();
    if (channelId != this.channelId) throw StateError('Channel mismatch.');
    final result = await _session._client.readRelatedLabels(
      source: source,
      selectedRecord: selectedRecord,
      channelId: channelId,
      domains: getDomains,
      read: (id, params) {
        _check();
        return workspace.dbContext.executeQuery(
          queryId: id,
          op: params,
          cache: false,
        );
      },
    );
    _check();
    return result;
  }
}
