import 'package:jcore/jux.dart';

import 'metax_gateway.dart';
import 'metax_models.dart';
import 'metax_query_service.dart';
import 'metax_workspace_schema.dart';

enum MetaXStage { ready, signingIn, syncing, syncFailed, selectingChannel, active, signingOut }

/// The bootstrap owner survives sign-in, retry, data-scope teardown and sign-out.
/// The native app provides the gateway and owns its transport lifetime.
final class MetaXAppController {
  MetaXAppController({required this.appId, required this.client}) {
    handle = router.register(appId, this);
  }

  final String appId;
  final MetaXGateway client;
  final router = StateRouter();
  late final StateHandle handle;
  MetaXStage _stage = MetaXStage.ready;
  String? _error;
  int? _channelId;
  RecordWorkspaceController? _workspace;
  ({MetaXModel model, Map<String, MetaXModel> models, MetaXWorkspaceSchema ux})? _catalog;
  bool _disposed = false;
  int _generation = 0;

  MetaXStage get stage => _stage;
  String? get error => _error;
  int? get channelId => _channelId;
  RecordWorkspaceController? get workspace => _workspace;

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
      _catalog = catalog;
      _publish(MetaXStage.selectingChannel);
    } catch (error) {
      if (generation == _generation) {
        _publish(MetaXStage.syncFailed, 'Could not sync schemas. $error');
      }
    }
  }

  /// Bind a fresh data scope only after the application has selected a channel.
  void selectChannel(int id) {
    if (_disposed || stage != MetaXStage.selectingChannel) return;
    final catalog = _catalog!;
    final schema = catalog.ux;
    try {
      final db = MetaXSessionQueryService(
        client: client,
        models: catalog.models.values,
      ).createDbContext();
      _workspace = RecordWorkspaceController(
        router: StateRouter(),
        dbContext: db,
        path: '$appId.${schema.workspace.key}',
        workspace: schema.workspace,
        surfaces: schema.surfaces,
        panels: schema.panels,
        sources: {
          for (final entry in catalog.models.entries)
            entry.key: (modelId: entry.value.id, writeQueryId: entry.value.writeQueryId),
        },
      );
      _channelId = id;
      _publish(MetaXStage.active);
    } catch (error) {
      _catalog = null;
      _publish(MetaXStage.syncFailed, 'Could not open workspace. $error');
    }
  }

  Future<void> signOut({Future<bool> Function()? confirmDiscard}) async {
    if (_disposed || (stage != MetaXStage.syncFailed && _catalog == null)) return;
    final workspace = _workspace;
    if (workspace != null) {
      if (workspace.isSaving) return;
      if (workspace.hasChanges) {
        if (confirmDiscard == null || !await workspace.confirmDiscardAll(confirmDiscard)) return;
        if (_disposed || workspace != _workspace) return;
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
    final workspace = _workspace;
    _workspace = null;
    _channelId = null;
    _catalog = null;
    workspace?.dispose();
    workspace?.dbContext.clear();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _detach();
    router.release(handle);
  }
}
