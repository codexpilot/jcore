/// Record Surface state shared by native and other Dart hosts.
library;

import '../data/db_context.dart';
import '../data/edited_values.dart';
import '../data/record_x.dart';
import '../model/data_model.dart';
import 'state_router.dart';
import 'visit_token.dart';

/// Owns one destination's selection, navigation and edit visit. The collection
/// snapshot lives in the injected [DbContext] and can serve many destinations.
class SurfaceController {
  /// Compatibility constructor for callers with an existing map registration.
  SurfaceController({
    required this._router,
    required this._handle,
    required this._dbContext,
    required this._modelId,
    this._writeQueryId = 5001,
  }) : _path = null;

  /// Registers this controller as the typed owner. Both initial enrollment
  /// and subsequent notifications expose this same live controller.
  SurfaceController.attached({
    required this._router,
    required String path,
    required this._dbContext,
    required this._modelId,
    required this._writeQueryId,
    required String initialPanel,
  }) : _path = path {
    _panelHistory.add(initialPanel);
    _handle = _router.register(path, this);
  }

  final StateRouter _router;
  final String? _path;
  late final StateHandle _handle;
  final DbContext _dbContext;
  final int _modelId;
  final int _writeQueryId;
  final List<String> _panelHistory = [];
  ModelCacheSubscription? _cacheSubscription;
  ModelCacheSnapshot? _snapshot;
  Object? _selectedRecordId;
  DataModel? _selection;
  RecordX? _draft;
  Map<String, dynamic>? _projection;
  VisitToken? _currentVisit;
  int _draftRevision = 0;
  Set<String>? _editsDuringSave;
  bool _disposed = false;
  int _readGeneration = 0;
  bool _isLoading = false;
  String? _loadError;
  String? _saveError;
  String? _refreshWarning;

  StateHandle get handle => _handle;
  String? get activePanel => _panelHistory.lastOrNull;
  bool get canGoBack => _panelHistory.length > (_path == null ? 0 : 1);
  bool get _live =>
      !_disposed && (_path == null || _router.lookup(_path) == _handle);
  bool get isLoading => _isLoading;
  String? get loadError => _loadError;
  String? get saveError => _saveError;
  String? get refreshWarning => _refreshWarning;
  VisitToken? get currentVisit => _currentVisit;
  int get draftRevision => _draftRevision;
  bool get isSaving => _editsDuringSave != null;
  bool get hasChanges => _draft?.isDirty ?? false;
  List<Map<String, dynamic>> get records =>
      _snapshot?.root.rowsByCode ?? const [];
  Map<String, dynamic>? get selectedRecord => _selection?.rowsByCode.single;

  /// Build a read-only projection once for all readers of this revision.
  Map<String, dynamic>? get draftRecord {
    final draft = _draft;
    if (draft == null) return null;
    return _projection ??= Map<String, dynamic>.unmodifiable({
      ...?draft.cachedModel?.rowsByCode.single,
      for (final entry in draft.toJson().entries)
        entry.key: freezeEditedValue(entry.value),
    });
  }

  /// Bind the logical destination once, independently of renderer lifetime.
  Future<void> initialize(String dataSource) async {
    if (!_live || _cacheSubscription != null) {
      throw StateError('A live Surface can bind its collection once.');
    }
    _cacheSubscription = _dbContext.subscribeModel(
      modelId: _modelId,
      uxId: 'surface',
      instanceId: _path ?? _handle.toString(),
      dataSource: dataSource,
      onChanged: _handleCacheUpdate,
    );
  }

  void _handleCacheUpdate(ModelCacheSnapshot? snapshot) {
    if (!_live) return;
    _snapshot = snapshot;
    if (snapshot == null || snapshot.isStale) {
      // DbContext invalidates in-flight reads before publishing this event.
      _readGeneration++;
      _isLoading = false;
      if (snapshot == null) {
        _selection = null;
        _selectedRecordId = null;
        _clearDraft();
        _loadError = _refreshWarning = null;
        if (_panelHistory.length > 1) _panelHistory.length = 1;
      }
    } else {
      _loadError = _refreshWarning = null;
      final id = _selectedRecordId;
      if (id != null) {
        // Keep the saved detail when an active-only list excludes that record.
        _selection = _rowFor(id) ?? _selection;
      }
    }
    _notifyChange({
      'snapshot': snapshot?.root,
      'revision': snapshot?.revision,
      'isStale': snapshot?.isStale,
    });
  }

  /// Reuse a valid publication. DbContext coalesces simultaneous refreshes.
  Future<void> load({bool force = false}) => _load(force: force);

  Future<void> _load({required bool force, bool afterSave = false}) async {
    if (!_live) return;
    if (_cacheSubscription == null) {
      throw StateError('Initialize the Surface before loading its collection.');
    }
    if (!force && _snapshot?.isStale == false && _loadError == null) return;
    final generation = ++_readGeneration;
    _isLoading = true;
    _loadError = _refreshWarning = null;
    _notifyChange({'isLoading': true, 'loadError': null});
    try {
      await _dbContext.refreshModel(_modelId);
    } catch (error) {
      if (_live && generation == _readGeneration) {
        _loadError = 'Load failed: $error';
        if (afterSave) {
          _refreshWarning =
              'Saved, but the collection could not refresh. $error';
        }
      }
    } finally {
      if (_live && generation == _readGeneration) {
        _isLoading = false;
        _notifyChange({'isLoading': false, 'loadError': _loadError});
      }
    }
  }

  DataModel? _rowFor(Object id) {
    final model = _snapshot?.root;
    if (model == null) return null;
    final column = model.columnIndexByCode('i');
    if (column < 0) return null;
    for (final row in model.data) {
      final value = row[column];
      if (value == id ||
          (value is BigInt && id is int && value == BigInt.from(id)) ||
          (value is int && id is BigInt && BigInt.from(value) == id)) {
        return DataModel(meta: model.meta, data: [row]);
      }
    }
    return null;
  }

  void selectRecord(Object recordId) {
    if (!_live) return;
    final row = _rowFor(recordId);
    if (_path != null && row == null) {
      throw StateError('Record $recordId is unavailable in this collection.');
    }
    _clearDraft();
    _selection = row;
    _selectedRecordId = row?.fieldByCode('i', 0) ?? recordId;
    _refreshWarning = null;
    _notifyChange({'selectedRecordId': _selectedRecordId});
  }

  /// Use the selected positional row directly. No point query is needed for
  /// the registered record Surface whose collection projects the form fields.
  Future<void> startEdit() async {
    if (!_live) return;
    final id = _selectedRecordId;
    if (id == null) throw StateError('No record selected');
    final record =
        _selection ??
        await _dbContext.fetchRecord(modelId: _modelId, recordId: id);
    if (!_live || id != _selectedRecordId) return;
    _beginVisit(
      _dbContext.openForEdit(record, modelId: _modelId, recordId: id),
    );
  }

  void startCreate() {
    if (!_live) return;
    _selection = null;
    _selectedRecordId = null;
    _beginVisit(_dbContext.openForCreate(modelId: _modelId));
  }

  void _beginVisit(RecordX draft) {
    _clearDraft();
    _draft = draft;
    _currentVisit = VisitToken.generate();
    _refreshWarning = null;
    _notifyChange({
      'draft': _draft,
      'visitToken': _currentVisit,
      'draftRevision': _draftRevision,
    });
  }

  void updateField(String fieldCode, dynamic value, VisitToken visitToken) {
    final draft = _draft;
    if (!_live || draft == null || _currentVisit != visitToken) return;
    draft.setField(fieldCode, value);
    _projection = null;
    _editsDuringSave?.add(fieldCode);
    _draftRevision++;
    _notifyChange({
      'draftRevision': _draftRevision,
      'field.$fieldCode': value,
      'hasChanges': draft.isDirty,
    });
  }

  /// Save one revision. A later edit must survive even if it reverted the
  /// field to its old baseline, so track touched codes instead of diffing JSON.
  Future<void> save(int capturedRevision) async {
    if (!_live || isSaving || capturedRevision != _draftRevision) return;
    final draft = _draft;
    if (draft == null) throw StateError('No draft to save');
    final visit = _currentVisit;
    final changed = _editsDuringSave = <String>{};
    bool current() =>
        _live && _currentVisit == visit && identical(_editsDuringSave, changed);
    _saveError = _refreshWarning = null;
    late final DataModel saved;
    try {
      // DbContext captures the sparse fields synchronously before any
      // observer can dispatch more input in response to the saving state.
      final write = _dbContext.saveChanges(draft, queryId: _writeQueryId);
      _notifyChange({'isSaving': true});
      saved = await write;
      if (!current()) return;
      if (!saved.isSuccess ||
          saved.modelId != _modelId ||
          saved.fieldByCode('i', 0) == null) {
        throw const FormatException('Invalid saved record.');
      }
    } catch (error) {
      if (!current()) return;
      _editsDuringSave = null;
      _saveError = 'Save failed: $error';
      _notifyChange({'isSaving': false, 'saveError': _saveError});
      if (_path == null) rethrow;
      return;
    }

    _selection = saved;
    _selectedRecordId = saved.fieldByCode('i', 0);
    _editsDuringSave = null;
    if (_draftRevision == capturedRevision) {
      _clearDraft();
      if (_path != null && canGoBack) _panelHistory.removeLast();
    } else {
      final rebased = _dbContext.openForEdit(
        saved,
        modelId: _modelId,
        recordId: _selectedRecordId,
      );
      for (final code in changed) {
        rebased.setField(code, draft.getField(code));
      }
      _draft = rebased;
      _projection = null;
    }
    _notifyChange({
      'isSaving': false,
      'savedRecord': saved,
      'draft': _draft,
      'visitToken': _currentVisit,
      'draftRevision': _draftRevision,
      'hasChanges': hasChanges,
      'activePanel': activePanel,
    });
    if (_path != null && _cacheSubscription != null) {
      await _load(force: true, afterSave: true);
    }
  }

  void _clearDraft() {
    _currentVisit = null;
    _draft = null;
    _projection = null;
    _draftRevision = 0;
    _editsDuringSave = null;
    _saveError = null;
  }

  /// The caller chooses the destination after confirming any discard guard.
  void cancelEdit() {
    _clearDraft();
    _notifyChange({
      'draft': null,
      'visitToken': null,
      'draftRevision': 0,
      'hasChanges': false,
    });
  }

  void navigateToPanel(String panelKey) {
    _panelHistory.add(panelKey);
    _notifyChange({'activePanel': panelKey});
  }

  bool goBack() {
    if (!canGoBack) return false;
    _panelHistory.removeLast();
    _refreshWarning = null;
    _notifyChange({'activePanel': activePanel});
    return true;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cacheSubscription?.close();
    _cacheSubscription = null;
    _snapshot = null;
    _selection = null;
    _clearDraft();
    _router.release(_handle);
  }

  void _notifyChange(Map<String, dynamic> changes) {
    if (_live) {
      _router.notify(
        _handle,
        _path == null ? changes : this,
        fields: changes.keys.toSet(),
      );
    }
  }
}
