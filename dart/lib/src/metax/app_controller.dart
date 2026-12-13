import 'package:jcore/data.dart' show DbContext;
import 'package:jcore/jux.dart';

import 'metax_input.dart';

import 'metax_gateway.dart';
import 'metax_models.dart';
import 'metax_query_service.dart';
import 'metax_workspace_schema.dart';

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
final class MetaXAppController {
  MetaXAppController({
    required this.appId,
    required this.client,
    this.validateSchema,
  }) {
    handle = router.register(appId, this);
  }

  final void Function(MetaXWorkspaceSchema)? validateSchema;
  final String appId;
  final MetaXGateway client;
  final router = StateRouter();
  late final StateHandle handle;
  MetaXStage _stage = MetaXStage.ready;
  String? _error;
  final _windows = <String, MetaXWindow>{};
  final _scopes = <int, _Scope>{};
  MetaXSessionData? _data;
  ({MetaXModel model, Map<String, MetaXModel> models, MetaXWorkspaceSchema ux})?
  _catalog;
  bool _disposed = false;
  int _generation = 0;

  MetaXStage get stage => _stage;
  String? get error => _error;
  MetaXSessionData? get data => _data;
  MetaXWindow? window([String id = 'main']) => _windows[id];
  int? get channelId => window()?.channelId;
  RecordWorkspaceController? get workspace => window()?.workspace;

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
      _data = MetaXSessionData._(client);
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
    if (name.isEmpty || !_data!.allows(channel)) {
      throw StateError('Unavailable window or channel.');
    }
    final scope =
        _scopes[channel] ??
        _Scope(
          MetaXSessionQueryService(
            client: client,
            models: catalog.models.values,
            domainIds: _data!._domainIds[channel] ?? const {},
          ).createDbContext(),
        );
    // Encode instance names separately from the definition path.
    String segment(String value) =>
        Uri.encodeComponent(value).replaceAll('.', '%2E');
    final workspace = RecordWorkspaceController(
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
    _windows[name] = MetaXWindow._(channel, workspace, _data!);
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

/// Schema catalogs are shared only within one sign-in. Failed requests are
/// removed so a control can retry without reauthenticating.
final class MetaXSessionData implements MetaXDomainSource {
  MetaXSessionData._(this._client);
  final MetaXGateway _client;
  bool _closed = false;
  Future<List<DomainXEntry>>? _domains;
  final _channels = <int>{};
  final _domainIds = <int, Set<int>>{};
  final _types = <int, Future<List<TypeXEntry>>>{};

  bool allows(int channel) => !_closed && _channels.contains(channel);

  @override
  Future<List<DomainXEntry>> getDomains() async {
    if (_closed) throw StateError('Session ended.');
    return _domains ??= _loadDomains();
  }

  Future<List<DomainXEntry>> _loadDomains() async {
    try {
      final entries = await _client.getDomains();
      if (_closed) throw StateError('Session ended.');
      for (final domain in entries) {
        if (domain.active == 1) {
          (_domainIds[domain.parent] ??= {}).add(domain.id);
        }
      }
      _channels.addAll(
        entries
            .where(
              (e) => matchesMetaXDomain(e, DomainSelectorMode.framework, null),
            )
            .map((e) => e.id),
      );
      return List.unmodifiable(entries);
    } catch (_) {
      _domains = null;
      rethrow;
    }
  }

  Future<List<TypeXEntry>> _loadTypes(int group) async {
    try {
      final entries = await _client.getTypeXCatalog(group: group);
      if (_closed) throw StateError('Session ended.');
      return List.unmodifiable(entries);
    } catch (_) {
      _types.remove(group);
      rethrow;
    }
  }
}

final class MetaXWindow implements MetaXDataSource {
  MetaXWindow._(this.channelId, this.workspace, this._session);
  final int channelId;
  final RecordWorkspaceController workspace;
  final MetaXSessionData _session;
  bool _closed = false;

  void _check() {
    if (_closed || _session._closed) throw StateError('Window closed.');
  }

  @override
  Future<List<DomainXEntry>> getDomains() async {
    _check();
    final domains = await _session.getDomains();
    _check();
    return domains;
  }

  @override
  Future<List<TypeXEntry>> getTypeXCatalog({required int group}) async {
    _check();
    final types = await (_session._types[group] ??= _session._loadTypes(group));
    _check();
    return types;
  }

  @override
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
  Future<({List<String> labels, bool mayBeTruncated})> resolveRelatedLabels({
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
