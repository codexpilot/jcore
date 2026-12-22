import 'dart:async';

import '../data/db_context.dart';
import 'catalog.dart';
import 'dimension_set.dart';
import 'state_router.dart';
import 'surface_controller.dart';
import 'uxdef.dart';
import 'visit_token.dart';

/// A configured source for a record surface. Multiple destinations can use it.
typedef RecordSource = ({int modelId, int writeQueryId});

/// Retains the surfaces and destination history for one window.
///
/// The application owns the scoped router and database. Closing this workspace
/// releases its subscriptions without invalidating other windows.
final class WorkspaceController {
  WorkspaceController({
    required this.router,
    required this.dbContext,
    required this.path,
    required this.workspace,
    required this.surfaces,
    required this.panels,
    required this.sources,
    this.dimensionSets = const {},
  }) {
    for (final destination in workspace.destinations) {
      final composition = surfaces[destination.viewKey]?.panels;
      final panel = panels[composition?.mobile.startingPanel];
      if (panel == null || !sources.containsKey(panel.dataSchemaRef)) {
        throw FormatException('Missing data binding for ${destination.id}.');
      }
    }
    handle = router.register(path, this);
    activate(workspace.initialDestination);
  }

  final StateRouter router;
  final DbContext dbContext;
  final String path;
  final WorkspaceDef workspace;
  final Map<String, SurfaceDef> surfaces;
  final Map<String, PanelDef> panels;
  final Map<String, RecordSource> sources;
  final Map<String, DimensionSet> dimensionSets;
  late final StateHandle handle;
  final _open = <String, SurfaceController>{};
  final _history = <String>[];
  bool _disposed = false;

  String? get activeDestination => _history.lastOrNull;
  SurfaceController? get active => _open[activeDestination];
  bool get hasChanges => _open.values.any((s) => s.hasChanges);

  /// Capture all retained visits before opening an asynchronous discard prompt.
  bool Function() captureGuard() {
    final visits = {
      for (final s in _open.values) s: (s.currentVisit, s.draftRevision),
    };
    return () =>
        !_disposed &&
        !isSaving &&
        visits.length == _open.length &&
        _open.values.every(
          (s) => visits[s] == (s.currentVisit, s.draftRevision),
        );
  }

  bool get isSaving => _open.values.any((s) => s.isSaving);
  bool get canGoBack =>
      _history.length > 1 ||
      (active?.canGoBack ?? false) ||
      (active?.canReturnFromRelated ?? false);

  /// Get collection view preference for a panel from the active Surface.
  /// Returns null if no active Surface or no preference set.
  Object? getCollectionViewPreference(String panelKey) {
    return active?.getCollectionViewPreference(panelKey);
  }

  /// A toolbar callback belongs to the Surface that built it.
  void setCollectionViewPreference(
    SurfaceController target,
    String panelKey,
    Object preference,
  ) {
    final id = activeDestination;
    if (_disposed ||
        target != active ||
        id == null ||
        _composition(id).mobile.startingPanel != panelKey) {
      return;
    }
    final config = panels[panelKey]?.collectionView;
    if (config == null ||
        (preference != 'auto' && !config.modes.contains(preference))) {
      return;
    }
    target.setCollectionViewPreference(panelKey, preference);
  }

  PanelComposition _composition(String id) {
    final destination = workspace.destinations.firstWhere((d) => d.id == id);
    return surfaces[destination.viewKey]!.panels!;
  }

  void activate(String id) {
    if (_disposed || activeDestination == id) return;
    final mobile = _composition(id).mobile;
    final retained = _open[id];
    if (retained == null) {
      final code = panels[mobile.startingPanel]!.dataSchemaRef;
      final source = sources[code]!;
      final surface = SurfaceController.attached(
        router: router,
        path: '$path.${Uri.encodeComponent(id).replaceAll('.', '%2E')}',
        dbContext: dbContext,
        modelId: source.modelId,
        writeQueryId: source.writeQueryId,
        initialPanel: mobile.startingPanel,
        isActive: () => activeDestination == id,
        relatedQueryId: _composition(id).desktop.relatedQueryId,
        relatedModelId: _composition(id).desktop.relatedModelId,
        relatedParentField: _composition(id).desktop.relatedParentField,
        relatedTableQueryId: _composition(id).desktop.relatedTableQueryId,
        relatedMapModelId: _composition(id).desktop.relatedMapModelId,
        relatedMapQueryId: _composition(id).desktop.relatedMapQueryId,
        relatedMapOwnerKind: _composition(id).desktop.relatedMapOwnerKind,
        relatedItemsQueryId: _composition(id).desktop.relatedItemsQueryId,
        relatedItemsKind: _composition(id).desktop.relatedItemsKind,
      );
      _open[id] = surface;
      // Initialize collection view preference from Panel definition.
      final panel = panels[mobile.startingPanel];
      if (panel?.collectionView != null) {
        surface.initializeCollectionViewPreference(
          mobile.startingPanel,
          panel!.collectionView!.defaultMode,
        );
      }
      unawaited(_load(surface, code));
    }
    _history.remove(id);
    _history.add(id);
    retained?.resume();
    router.notify(handle, this);
  }

  Future<void> _load(SurfaceController surface, String code) async {
    await surface.initialize(code);
    if (!_disposed && _open.containsValue(surface)) await surface.load();
  }

  /// Navigation retains drafts. Closing releases only the selected destination.
  Future<void> close(Future<bool> Function() confirmDiscard) async {
    // Wait for all pending writes across all surfaces (D18A)
    final pendingWrites = _open.values
        .map((s) => s.pendingWrite)
        .whereType<Future<void>>()
        .toList();
    
    if (pendingWrites.isNotEmpty) {
      await Future.wait(pendingWrites);
    }
    
    // Recheck visits and revisions after writes complete
    final surface = active;
    if (surface == null ||
        !await _mayLeave(surface, confirmDiscard) ||
        !identical(surface, active) ||
        surface.isSaving) {
      return;
    }
    _open.remove(_history.removeLast())!.dispose();
    if (_history.isEmpty && _open.isNotEmpty) _history.add(_open.keys.last);
    active?.resume();
    router.notify(handle, this);
  }

  Future<bool> _mayLeave(
    SurfaceController surface,
    Future<bool> Function() confirmDiscard,
  ) async {
    if (surface.isSaving) return false;
    final revision = surface.draftRevision;
    final visit = surface.currentVisit;
    if (surface.hasChanges && !await confirmDiscard()) {
      return false;
    }
    return !_disposed &&
        identical(surface, active) &&
        !surface.isSaving &&
        visit == surface.currentVisit &&
        revision == surface.draftRevision;
  }

  /// Only declared, editable fields on this still-current visit may mutate it.
  void updateField(
    SurfaceController target,
    VisitToken visit,
    String field,
    Object? value,
  ) {
    if (_disposed || target != active || target.currentVisit != visit) return;
    final binding = panels[target.activePanel]?.fields
        .where((f) => f.key == field)
        .singleOrNull;
    if (binding == null ||
        !binding.canEdit(
          recordId: target.draftRecord?['i'],
          saving: target.isSaving,
        )) {
      return;
    }
    router.dispatch<SurfaceController>(
      target.handle,
      (owner) => owner.updateField(field, value, visit),
    );
  }

  /// Dispatch an action from the visible collection while another Panel is
  /// active. Switching records or creating a record observes the same discard
  /// guard as Back and Close.
  Future<void> dispatchFromCollection(
    SurfaceController target,
    String command, {
    required Future<bool> Function() confirmDiscard,
    Object? recordId,
  }) async {
    if (_disposed || !identical(target, active)) return;
    final destination = activeDestination!;
    final mobile = _composition(destination).mobile;
    final collection = panels[mobile.startingPanel];
    if (collection == null || collection.uix != UIX.collectionPanel) return;
    if (command != 'select_row' &&
        !collection.commands.any((c) => c.command == command)) {
      return;
    }
    if (command == 'refresh') {
      await target.load(force: true);
      return;
    }
    if (command != 'select_row' && command != 'create') return;
    if (command == 'select_row' &&
        (recordId == null ||
            !target.records.any((row) => row['i'] == recordId))) {
      return;
    }
    if (command == 'select_row' && target.selectedRecord?['i'] == recordId) {
      return;
    }
    final previousPanel = target.activePanel;
    final previousId = target.selectedRecord?['i'];
    if (!await _mayLeave(target, confirmDiscard) ||
        activeDestination != destination ||
        target.activePanel != previousPanel ||
        target.selectedRecord?['i'] != previousId ||
        (command == 'select_row' &&
            !target.records.any((row) => row['i'] == recordId))) {
      return;
    }
    if (target.currentVisit != null) target.cancelEdit();
    target.returnFromRelated();
    target.returnToInitialPanel();
    await dispatch(
      target,
      command,
      confirmDiscard: confirmDiscard,
      recordId: recordId,
    );
  }

  /// Resolve the transition from the current definition, never the screen width.
  Future<void> dispatch(
    SurfaceController target,
    String command, {
    required Future<bool> Function() confirmDiscard,
    Object? recordId,
  }) async {
    if (_disposed || !identical(target, active)) {
      return;
    }
    if (command == 'back' && target.canReturnFromRelated) {
      target.returnFromRelated();
      return;
    }
    final panel = panels[target.activePanel]!;
    final transition = _composition(activeDestination!)
        .mobile
        .transitions[command];
    if (command != 'select_row' &&
        command != 'back' &&
        !panel.commands.any((c) => c.command == command)) {
      return;
    }
    if (command == 'related') {
      target.openRelated();
      return;
    }
    if (command != 'back' && command != 'select_row') {
      target.returnFromRelated();
    }
    switch (command) {
      case 'refresh':
        await target.load(force: true);
      case 'select_row':
        if (panel.key !=
                _composition(activeDestination!).mobile.startingPanel ||
            transition == null ||
            recordId == null ||
            target.currentVisit != null) {
          return;
        }
        target.selectRecord(recordId);
        target.navigateToPanel(transition);
      case 'edit':
      case 'create':
        if (transition == null || target.currentVisit != null) return;
        if (command == 'edit') {
          await target.startEdit();
        } else {
          target.startCreate();
        }
        if (!_disposed &&
            _open.containsValue(target) &&
            target.currentVisit != null) {
          target.navigateToPanel(transition);
        }
      case 'save':
        if (target.currentVisit != null &&
            target.hasChanges &&
            !target.isSaving) {
          final panel = panels[target.activePanel];
          final record = target.draftRecord;
          if (panel != null &&
              record != null &&
              !panel.matchesDimensionPins(record)) {
            return;
          }
          await target.save(target.draftRevision);
        }
      case 'cancel':
      case 'back':
        if (!await _mayLeave(target, confirmDiscard) ||
            !identical(target, active) ||
            target.isSaving) {
          return;
        }
        if (target.currentVisit != null) target.cancelEdit();
        if (!target.goBack() && _history.length > 1) {
          _history.removeLast();
          active?.resume();
          router.notify(handle, this);
        }
    }
  }

  /// Recheck the retained visits after returning from a modal confirmation.
  Future<bool> confirmDiscardAll(Future<bool> Function() confirm) async {
    if (_disposed || isSaving) return false;
    final stillCurrent = captureGuard();
    return await confirm() && stillCurrent();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final surface in _open.values) {
      surface.dispose();
    }
    _open.clear();
    _history.clear();
    router.release(handle);
  }
}
