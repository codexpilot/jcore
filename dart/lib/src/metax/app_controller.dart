import 'package:jcore/data.dart' show DbContext;
import 'package:jcore/jux.dart';

import 'api_gateway.dart';
import 'metax_input.dart';
import 'api_models.dart';
import 'workspace_schema.dart';
import 'query_service.dart';
import 'workspace_data.dart';

enum MetaXStage {
  ready,
  signingIn,
  syncing,
  syncFailed,
  selectingChannel,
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
  }) {
    handle = router.register(appId, this);
  }

  final void Function(WorkspaceSchema)? validateSchema;
  final String appId;
  final ApiGateway client;
  final router = StateRouter();
  late final StateHandle handle;
  MetaXStage _stage = MetaXStage.ready;
  String? _error;
  final _windows = <String, JuxWindow>{};
  final _scopes = <int, _Scope>{};
  JuxSessionData? _data;
  ({MetaXModel model, Map<String, MetaXModel> models, WorkspaceSchema ux})?
  _catalog;
  bool _disposed = false;
  int _generation = 0;

  MetaXStage get stage => _stage;
  String? get error => _error;
  JuxSessionData? get data => _data;
  JuxWindow? window([String id = 'main']) => _windows[id];
  int? get channelId => window()?.channelId;
  WorkspaceController? get workspace => window()?.workspace;

  void _publish(MetaXStage stage, [String? error]) {
    if (_disposed) return;
    _stage = stage;
    _error = error;
    router.notify(handle, this);
  }

  Future<void> signIn(String username, String password) async {
    if (_disposed || stage != MetaXStage.ready) return;
    _publish(MetaXStage.signingIn);
    try {
      await client.authenticate(username, password);
    } catch (error) {
      _publish(MetaXStage.ready, 'Sign in failed. $error');
      return;
    }
    if (!_disposed) await _sync();
  }

  Future<void> retry() async {
    if (!_disposed && stage == MetaXStage.syncFailed) await _sync();
  }

  Future<void> _sync() async {
    final generation = ++_generation;
    _publish(MetaXStage.syncing);
    try {
      final catalog = await client.syncWorkspace();
      if (_disposed || generation != _generation) return;
      validateSchema?.call(catalog.ux);
      _catalog = catalog;
      _data = JuxSessionData._(client);
      _publish(MetaXStage.selectingChannel);
    } catch (error) {
      if (generation == _generation) {
        _publish(MetaXStage.syncFailed, 'Could not sync schemas. $error');
      }
    }
  }

  void selectChannel(int id) {
    if (_disposed || stage != MetaXStage.selectingChannel) return;
    try {
      _attach('main', id);
      _publish(MetaXStage.active);
    } catch (error) {
      _detach();
      _publish(MetaXStage.syncFailed, 'Could not open workspace. $error');
    }
  }

  void _attach(String name, int channel) {
    final catalog = _catalog!;
    final schema = catalog.ux;
    final session = _data!;
    if (name.isEmpty || !session.allows(channel)) {
      throw StateError('Unavailable window or channel.');
    }
    final scope =
        _scopes[channel] ??
        _Scope(
          SessionQueryService(
            client: client,
            models: catalog.models.values,
            allowsDomain: (id) => session._allowsDomain(channel, id),
          ).createDbContext(),
        );
    // Encode instance names separately from the definition path.
    String segment(String value) =>
        Uri.encodeComponent(value).replaceAll('.', '%2E');
    final workspace = WorkspaceController(
      router: scope.router,
      dbContext: scope.db,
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
    );
    _release(name);
    _scopes[channel] = scope;
    _windows[name] = JuxWindow._(channel, workspace, session);
  }

  void _release(String name) {
    final window = _windows.remove(name);
    if (window == null) return;
    window._closed = true;
    window.workspace.dispose();
    if (!_windows.values.any((other) => other.channelId == window.channelId)) {
      _scopes.remove(window.channelId)!.db.clear();
    }
  }

  /// A null channel closes a window. Prepare the replacement before releasing
  /// the old binding. Concurrent edits or session changes cancel the decision.
  Future<bool> setWindow(
    String name,
    int? channel, {
    Future<bool> Function()? confirmDiscard,
  }) async {
    if (_disposed ||
        _catalog == null ||
        name.isEmpty ||
        (channel != null && !_data!.allows(channel))) {
      return false;
    }
    final old = _windows[name];
    if (old?.channelId == channel) return true;
    if (old != null) {
      final workspace = old.workspace;
      if (workspace.isSaving) return false;
      if (workspace.hasChanges &&
          (confirmDiscard == null ||
              !await workspace.confirmDiscardAll(confirmDiscard))) {
        return false;
      }
      if (old != _windows[name]) return false;
    }
    if (channel == null) {
      _release(name);
    } else {
      _attach(name, channel);
    }
    _publish(
      window() == null ? MetaXStage.selectingChannel : MetaXStage.active,
    );
    return true;
  }

  Future<void> signOut({Future<bool> Function()? confirmDiscard}) async {
    if (_disposed ||
        (stage != MetaXStage.syncFailed &&
            stage != MetaXStage.syncing &&
            _catalog == null)) {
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
    _publish(MetaXStage.signingOut);
    try {
      await client.signOut();
      _publish(MetaXStage.ready);
    } catch (error) {
      _publish(MetaXStage.ready, 'Could not end the AIXHub session. $error');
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
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _detach();
    router.release(handle);
  }
}

final class _Scope {
  _Scope(this.db);
  final DbContext db;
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
      if (matchesMetaXDomain(domain, DomainSelectorMode.framework, null)) {
        channels.add(domain.id);
      }
      (ids[domain.parent] ??= {}).add(domain.id);
    }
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

final class JuxWindow implements IWorkspaceData {
  JuxWindow._(this.channelId, this.workspace, this._session);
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
            _session._allowsDomain(channelId, entry.id),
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
