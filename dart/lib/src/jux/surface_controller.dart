/// Surface-level state management (no Flutter dependencies).
///
/// SurfaceController manages:
/// - DbContext subscription for cached model data
/// - RecordX draft for editing (with visit token isolation)
/// - Selected record ID
/// - Panel navigation history
/// - Draft revision counter for concurrent Save + typing detection
///
/// Usage:
/// ```dart
/// final router = StateRouter();
/// final handle = router.register('app.workspace.surface', surfaceState);
///
/// final controller = SurfaceController(
///   router: router,
///   handle: handle,
///   dbContext: DbContext.instance,
///   modelId: 104,
/// );
///
/// await controller.initialize('modelx');
///
/// // Select and edit
/// controller.selectRecord('42');
/// await controller.startEdit();
/// final visit = controller.currentVisit!;
/// controller.updateField('n', 'New Name', visit);
///
/// // Save
/// final capturedRevision = controller.draftRevision;
/// await controller.save(capturedRevision);
///
/// // Dispose
/// controller.dispose();
/// ```
library;

import 'dart:async';

import '../data/db_context.dart';
import '../model/data_model.dart';
import '../data/record_x.dart';
import 'state_handle.dart';
import 'state_router.dart';
import 'visit_token.dart';

/// Surface-level controller coordinating DbContext, drafts, and StateRouter.
class SurfaceController {
  SurfaceController({
    required StateRouter router,
    required StateHandle handle,
    required DbContext dbContext,
    required int modelId,
  }) : _router = router,
       _handle = handle,
       _dbContext = dbContext,
       _modelId = modelId;

  final StateRouter _router;
  final StateHandle _handle;
  final DbContext _dbContext;
  final int _modelId;

  ModelCacheSubscription? _cacheSubscription;
  DataModel? _snapshot;
  RecordX? _draft;
  String? _selectedRecordId;
  VisitToken? _currentVisit;
  int _draftRevision = 0;
  bool _isSaving = false;
  final List<String> _panelHistory = [];

  /// Current visit token (renewed on startEdit/startCreate)
  VisitToken? get currentVisit => _currentVisit;

  /// Draft revision counter (incremented on each field update)
  int get draftRevision => _draftRevision;

  /// Whether a save operation is in progress
  bool get isSaving => _isSaving;

  /// Whether draft has unsaved changes
  bool get hasChanges => _draft?.isDirty ?? false;

  /// Initialize subscription to DbContext cache
  Future<void> initialize(String dataSource) async {
    _cacheSubscription = _dbContext.subscribeModel(
      modelId: _modelId,
      uxId: 'surface',
      instanceId: _handle.toString(),
      dataSource: dataSource,
      onChanged: _handleCacheUpdate,
    );
  }

  void _handleCacheUpdate(ModelCacheSnapshot? snapshot) {
    _snapshot = snapshot?.root;
    _notifyChange({
      'snapshot': snapshot?.root,
      'revision': snapshot?.revision,
      'isStale': snapshot?.isStale,
    });
  }

  /// Select a record by ID
  void selectRecord(String recordId) {
    if (_selectedRecordId == recordId) {
      return;
    }

    _selectedRecordId = recordId;
    _notifyChange({'selectedRecordId': recordId});
  }

  /// Start editing the selected record
  Future<void> startEdit() async {
    if (_selectedRecordId == null) {
      throw StateError('No record selected');
    }

    final snapshot = _snapshot;
    if (snapshot == null) {
      throw StateError('No snapshot available');
    }

    // Fetch the full record for editing
    final recordModel = await _dbContext.fetchRecord(
      modelId: _modelId,
      recordId: _selectedRecordId,
    );

    _draft = _dbContext.openForEdit(
      recordModel,
      modelId: _modelId,
      recordId: _selectedRecordId,
    );
    _currentVisit = VisitToken.generate();
    _draftRevision = 0;

    _notifyChange({
      'draft': _draft,
      'visitToken': _currentVisit,
      'draftRevision': _draftRevision,
    });
  }

  /// Start creating a new record
  void startCreate() {
    _draft = _dbContext.openForCreate(modelId: _modelId);
    _currentVisit = VisitToken.generate();
    _draftRevision = 0;
    _selectedRecordId = null;

    _notifyChange({
      'draft': _draft,
      'visitToken': _currentVisit,
      'draftRevision': _draftRevision,
    });
  }

  /// Update a draft field (checks visit token for stale callbacks)
  void updateField(String fieldCode, dynamic value, VisitToken visitToken) {
    if (_draft == null) {
      throw StateError('No draft active');
    }

    // Reject stale callbacks
    if (_currentVisit != visitToken) {
      return;
    }

    _draft!.setField(fieldCode, value);
    _draftRevision++;

    _notifyChange({
      'draftRevision': _draftRevision,
      'hasChanges': _draft!.isDirty,
    });
  }

  /// Save draft changes (concurrent edit detection via revision)
  Future<void> save(int capturedRevision) async {
    if (_draft == null) {
      throw StateError('No draft to save');
    }

    _isSaving = true;
    _notifyChange({'isSaving': true});

    try {
      final savedModel = await _dbContext.saveChanges(_draft!);

      // Check if user typed during save
      if (_draftRevision == capturedRevision) {
        // No concurrent edits - clear draft
        _draft = null;
        _currentVisit = null;
        _draftRevision = 0;

        _notifyChange({
          'draft': null,
          'visitToken': null,
          'draftRevision': 0,
          'hasChanges': false,
          'savedRecord': savedModel,
        });
      } else {
        // Concurrent edits - preserve draft and re-open with fresh baseline
        final recordId = savedModel.fieldByCode('i', 0);
        _draft = _dbContext.openForEdit(
          savedModel,
          modelId: _modelId,
          recordId: recordId,
        );

        // Reapply pending changes from current draft
        // (Note: This is simplified - real implementation would merge changes)

        _notifyChange({
          'saveCompleted': true,
          'hasChanges': _draft!.isDirty,
          'savedRecord': savedModel,
        });
      }
    } finally {
      _isSaving = false;
      _notifyChange({'isSaving': false});
    }
  }

  /// Cancel editing and discard draft
  void cancelEdit() {
    _draft = null;
    _currentVisit = null;
    _draftRevision = 0;

    _notifyChange({
      'draft': null,
      'visitToken': null,
      'draftRevision': 0,
      'hasChanges': false,
    });
  }

  /// Navigate to a panel
  void navigateToPanel(String panelKey) {
    _panelHistory.add(panelKey);
    _notifyChange({'activePanel': panelKey});
  }

  /// Go back in panel history
  bool goBack() {
    if (_panelHistory.isEmpty) {
      return false;
    }

    _panelHistory.removeLast();
    final previousPanel = _panelHistory.isEmpty ? null : _panelHistory.last;

    _notifyChange({'activePanel': previousPanel});
    return true;
  }

  /// Dispose resources
  void dispose() {
    _cacheSubscription?.close();
    _cacheSubscription = null;
    _router.release(_handle);
  }

  void _notifyChange(Map<String, dynamic> changes) {
    _router.notify(_handle, changes);
  }
}
