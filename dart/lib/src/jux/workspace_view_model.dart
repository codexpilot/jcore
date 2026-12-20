/// Workspace-level view model for managing full views and navigation.
library;

import '../data/db_context.dart';
import '../data/edited_values.dart';
import '../model/data_model.dart';
import '../data/query_service.dart';
import 'view_model.dart';
import 'uxdef.dart';

/// View model for workspace-level state and navigation.
///
/// Manages:
/// - Active destination and full view
/// - Navigation between destinations
/// - Unsaved change guards
/// - Workspace-level operations
class WorkspaceViewModel extends IViewModel {
  WorkspaceViewModel({required this._workspace})
    : _activeDestination = _workspace.initialDestination;

  final WorkspaceDef _workspace;
  String _activeDestination;

  /// Current active destination ID.
  String get activeDestination => _activeDestination;

  /// Workspace definition.
  WorkspaceDef get workspace => _workspace;

  /// Navigate to a destination.
  ///
  /// Returns false if navigation was blocked (e.g., unsaved changes).
  Future<bool> navigateTo(String destinationId) async {
    if (!_workspace.destinations.any((d) => d.id == destinationId)) {
      setError('Unknown destination: $destinationId');
      return false;
    }

    // Check for unsaved changes in current view
    if (_hasUnsavedChanges != null && _hasUnsavedChanges!()) {
      // Caller should show confirmation dialog
      return false;
    }

    _activeDestination = destinationId;
    notifyListeners();
    return true;
  }

  /// Optional callback to check for unsaved changes before navigation.
  bool Function()? _hasUnsavedChanges;

  /// Register a callback to check for unsaved changes.
  void registerUnsavedChangesCheck(bool Function() check) {
    _hasUnsavedChanges = check;
  }

  /// Unregister the unsaved changes check.
  void unregisterUnsavedChangesCheck() {
    _hasUnsavedChanges = null;
  }

  @override
  Future<void> load() async {
    // Workspace loads its initial destination view, not data itself.
    // No-op for workspace-level state.
  }
}

/// View model for a composed full view with multiple panels.
///
/// Manages:
/// - Collection data loading and retry
/// - Shared state across panels
/// - Panel visibility and transitions
/// - Selection state
/// - Draft state with validation
class ComposedViewModel extends IViewModel {
  ComposedViewModel({required this._queryService, required this._fullView});

  final IQueryService _queryService;
  final FullViewDef _fullView;

  DataModel? _model;
  Map<String, dynamic>? _selectedRecord;
  Map<String, dynamic>? _draftRecord;
  String? _activePanel;
  bool _isReading = false;
  bool _isWriting = false;
  DateTime? _lastSaveCompletedAt;
  DbContext? _cacheContext;
  int? _cachedModelId;
  ModelCacheSubscription? _cacheSubscription;
  bool _disposed = false;

  /// Shares the session's collection snapshot for this Surface's data source.
  void bindModelCache({
    required DbContext context,
    required int modelId,
    required String uxId,
    required String instanceId,
    required String dataSource,
  }) {
    if (_disposed || _cacheSubscription != null) {
      throw StateError('A live Surface can bind its collection once.');
    }
    _cacheContext = context;
    _cachedModelId = modelId;
    _model = null;
    _cacheSubscription = context.subscribeModel(
      modelId: modelId,
      uxId: uxId,
      instanceId: instanceId,
      dataSource: dataSource,
      onChanged: (snapshot) {
        _model = snapshot?.root;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _cacheSubscription?.close();
    _cacheSubscription = null;
    _cacheContext = null;
    _model = null;
    super.dispose();
  }

  /// Full view definition.
  FullViewDef get fullView => _fullView;

  /// The current collection result.
  DataModel? get model => _model;

  /// The shared field-code view of the current collection snapshot.
  List<Map<String, dynamic>> get records => _model?.rowsByCode ?? const [];

  /// Currently selected record.
  Map<String, dynamic>? get selectedRecord => _selectedRecord;

  /// The current draft as a read-only snapshot.
  ///
  /// Apply changes with [updateDraft].
  Map<String, dynamic>? get draftRecord => _draftRecord == null
      ? null
      : freezeEditedValue(_draftRecord!) as Map<String, dynamic>;

  /// Active panel key (for mobile).
  String? get activePanel => _activePanel;

  /// Whether there are unsaved changes.
  bool get hasUnsavedChanges =>
      _draftRecord != null &&
      _changedFields(_draftRecord!, _selectedRecord).isNotEmpty;

  /// Whether a read operation is in progress.
  bool get isReading => _isReading;

  /// Whether a write operation is in progress.
  bool get isWriting => _isWriting;

  @override
  bool get isLoading => _isReading || _isWriting;

  /// Load collection data.
  @override
  Future<void> load({int? listOperationId}) async {
    listOperationId ??= 2000; // Default list operation
    if (_isReading) {
      throw StateError('Load already in progress');
    }
    if (_isWriting) {
      throw StateError('Cannot load during save');
    }
    final loadStartedAt = DateTime.now();
    _isReading = true;
    notifyListeners();
    try {
      final context = _cacheContext;
      if (context != null) {
        await context.refreshModel(_cachedModelId!);
        if (_disposed) return;
        _isReading = false;
        clearError();
        notifyListeners();
        return;
      }

      final result = await _queryService.executeQuery(listOperationId, {});
      if (_disposed) return;

      // Discard stale data if a save completed during this load
      if (_lastSaveCompletedAt != null &&
          _lastSaveCompletedAt!.isAfter(loadStartedAt)) {
        _isReading = false;
        notifyListeners();
        return; // Keep fresh data from save, discard stale load results
      }

      _model = result;
      _isReading = false;
      clearError();
      notifyListeners();
    } catch (e) {
      _isReading = false;
      if (!_disposed) setError('Load failed: $e');
      rethrow;
    }
  }

  /// Select a record.
  void selectRecord(Map<String, dynamic> record) {
    if (_isWriting) {
      throw StateError('Cannot change selection during save');
    }
    _selectedRecord = freezeEditedValue(record) as Map<String, dynamic>;
    _draftRecord = null;
    notifyListeners();
  }

  /// Clear selection.
  void clearSelection() {
    if (_isWriting) {
      throw StateError('Cannot clear selection during save');
    }
    _selectedRecord = null;
    _draftRecord = null;
    notifyListeners();
  }

  /// Start editing (create draft from selected record).
  void startEdit() {
    if (_selectedRecord == null) {
      throw StateError('No record selected');
    }
    if (_isWriting) {
      throw StateError('Cannot start edit during save');
    }
    _draftRecord = Map<String, dynamic>.from(
      copyEditedValue(_selectedRecord!) as Map,
    );
    notifyListeners();
  }

  /// Updates a field in the draft.
  ///
  /// The record identity and version must remain equal to the selected record.
  /// Throws a [StateError] if no draft is active or a save is in progress.
  /// Throws an [ArgumentError] if the identity or version changes.
  void updateDraft(String fieldKey, dynamic value) {
    if (_draftRecord == null) {
      throw StateError('No draft active');
    }
    if (_isWriting) {
      throw StateError('Cannot edit during save');
    }
    if ((fieldKey == 'i' || fieldKey == 'v') &&
        (!(_selectedRecord?.containsKey(fieldKey) ?? false) ||
            !editedValuesEqual(value, _selectedRecord![fieldKey]))) {
      throw ArgumentError.value(
        fieldKey,
        'fieldKey',
        'Record identity and version cannot be changed',
      );
    }
    _draftRecord![fieldKey] = copyEditedValue(value);
    notifyListeners();
  }

  /// Cancel editing (discard draft).
  void cancelEdit() {
    if (_isWriting) {
      throw StateError('Cannot cancel edit during save');
    }
    _draftRecord = null;
    clearError();
    notifyListeners();
  }

  /// Save the draft.
  Future<Map<String, dynamic>> saveDraft(int saveOperationId) async {
    if (_draftRecord == null) {
      throw StateError('No draft to save');
    }
    if (_isWriting) {
      throw StateError('Save already in progress');
    }
    final cacheContext = _cacheContext;
    _isWriting = true;
    notifyListeners();
    try {
      // Build sparse update payload: only changed fields + ID
      // Never send server-managed fields (d, e) or immutable fields (c, f, txis)
      final payload = _buildSparsePayload(_draftRecord!, _selectedRecord);

      final result = await _queryService.executeQuery(saveOperationId, payload);
      if (!result.isSuccess || result.data.length != 1) {
        throw const FormatException('A record save must return one main row.');
      }

      // Convert saved positional row to map for view model
      final saved = <String, dynamic>{
        for (
          var i = 1;
          i < result.meta.length && i - 1 < result.data[0].length;
          i++
        )
          result.meta[i].c: result.data[0][i - 1],
      };

      cacheContext?.markQueryWritten(saveOperationId);
      if (_disposed) return saved;

      // Update the selected record
      _selectedRecord = freezeEditedValue(saved) as Map<String, dynamic>;
      final id = saved['i'];

      // Update the cached collection if present
      final collection = _model;
      if (cacheContext == null && collection != null && id != null) {
        // Find the ID column index from metadata
        final idColumnIndex = collection.columnIndexByCode('i');
        if (idColumnIndex >= 0) {
          // Find the row with matching ID
          final rows = collection.data;
          final index = rows.indexWhere((row) => row[idColumnIndex] == id);

          if (index >= 0) {
            // Replace the row with the saved one
            final updatedRows = List<List<dynamic>>.from(rows);
            updatedRows[index] = result.data.single;

            _model = DataModel(data: updatedRows, meta: collection.meta);
          }
        }
      }

      _draftRecord = null;
      _isWriting = false;
      _lastSaveCompletedAt = DateTime.now();
      clearError();
      notifyListeners();
      return saved;
    } catch (e) {
      _isWriting = false;
      if (!_disposed) setError('Save failed: $e');
      // Preserve draft on failure so user can retry
      rethrow;
    }
  }

  /// Set the active panel (mobile).
  void setActivePanel(String panelKey) {
    _activePanel = panelKey;
    notifyListeners();
  }
}

/// Build sparse payload for save: only changed fields, no immutable ones.
///
/// Immutable fields (never send): d (timestamp), e (editor), c (code)
/// All other fields are editable and sent when changed
Map<String, dynamic> _buildSparsePayload(
  Map<String, dynamic> draft,
  Map<String, dynamic>? original,
) {
  final isCreate =
      draft['i'] == null || draft['i'] == 0 || draft['i'] == BigInt.zero;
  final changes =
      (isCreate ? _changedFields(draft, null) : _changedFields(draft, original))
        ..remove('c');
  return {
    if (draft.containsKey('i')) 'i': draft['i'],
    if (!isCreate && draft.containsKey('v')) 'v': draft['v'],
    ...changes,
  };
}

Map<String, dynamic> _changedFields(
  Map<String, dynamic> draft,
  Map<String, dynamic>? original,
) {
  const managed = {'i', 'd', 'e', 'v'};
  return {
    for (final entry in draft.entries)
      if (!managed.contains(entry.key) &&
          (original == null ||
              !original.containsKey(entry.key) ||
              !editedValuesEqual(entry.value, original[entry.key])))
        entry.key: entry.value,
  };
}
