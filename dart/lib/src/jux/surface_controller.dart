/// Record Surface state shared by native and other Dart hosts.
library;

import 'dart:async';

import '../data/db_context.dart';
import '../data/edited_values.dart';
import '../data/query_service.dart';
import '../data/record_x.dart';
import '../model/data_model.dart';
import '../processing/backend.dart' as engine;
import 'collection_query.dart';
import 'collection_view.dart';
import 'state_router.dart';
import 'mapx_owner_matcher.dart';
import 'visit_token.dart';

part 'surface_route.dart';

typedef FieldConflict = ({Object? original, Object? local, Object? remote});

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
  }) : readChildren = null,
       onProjection = null,
       _path = null,
       _isActive = null,
       _relatedQueryId = null,
       _relatedModelId = null,
       _relatedParentField = null,
       _relatedTableQueryId = null,
       _relatedMapModelId = null,
       _relatedMapQueryId = null,
       _relatedMapOwnerKind = null,
       _relatedItemsQueryId = null,
       _relatedItemsKind = null;

  /// Registers this controller as the typed owner. Both initial enrollment
  /// and subsequent notifications expose this same live controller.
  SurfaceController.attached({
    required this._router,
    required String path,
    required this._dbContext,
    required this._modelId,
    required this._writeQueryId,
    required String initialPanel,
    this._isActive,
    this.readChildren,
    this.onProjection,
    int? relatedQueryId,
    int? relatedModelId,
    String? relatedParentField,
    int? relatedTableQueryId,
    int? relatedMapModelId,
    int? relatedMapQueryId,
    String? relatedMapOwnerKind,
    int? relatedItemsQueryId,
    String? relatedItemsKind,
  }) : _path = path,
       // ignore: prefer_initializing_formals
       _relatedQueryId = relatedQueryId,
       // ignore: prefer_initializing_formals
       _relatedModelId = relatedModelId,
       // ignore: prefer_initializing_formals
       _relatedParentField = relatedParentField,
       // ignore: prefer_initializing_formals
       _relatedTableQueryId = relatedTableQueryId,
       // ignore: prefer_initializing_formals
       _relatedMapModelId = relatedMapModelId,
       // ignore: prefer_initializing_formals
       _relatedMapQueryId = relatedMapQueryId,
       // ignore: prefer_initializing_formals
       _relatedMapOwnerKind = relatedMapOwnerKind,
       // ignore: prefer_initializing_formals
       _relatedItemsQueryId = relatedItemsQueryId,
       // ignore: prefer_initializing_formals
       _relatedItemsKind = relatedItemsKind {
    _panelHistory.add(initialPanel);
    _activePanel = initialPanel;
    _handle = _router.register(path, this);
  }

  /// For a direct child relationship, the authorized owner supplies the
  /// scoped read. Other relationships use the existing typed MapX resolver.
  final Future<DataModel> Function(Object, bool)? readChildren;

  /// Observe only current reads. A null result denotes an incompatible
  /// projection that was rejected before it could enter the cache.
  final void Function(int modelId, DataModel? rows)? onProjection;
  final StateRouter _router;
  final String? _path;
  late final StateHandle _handle;
  final DbContext _dbContext;
  final int _modelId;
  // A read-only placement owner must never create a draft or submit a write.
  final int? _writeQueryId;
  final bool Function()? _isActive;
  final int? _relatedQueryId;
  final int? _relatedModelId;
  final String? _relatedParentField;
  final int? _relatedTableQueryId;
  final int? _relatedMapModelId;
  final int? _relatedMapQueryId;
  final String? _relatedMapOwnerKind;
  final int? _relatedItemsQueryId;
  final String? _relatedItemsKind;
  final List<String> _panelHistory = [];
  String? _activePanel;
  final _collectionQueries =
      <String, ({CollectionQuery query, bool related})>{};
  ModelCacheSubscription? _cacheSubscription;
  ModelCacheSnapshot? _snapshot;
  Object? _selectedRecordId;
  DataModel? _selection;
  RecordX? _draft;
  final _conflicts = <String, FieldConflict>{};
  bool _refreshedDuringSave = false;
  Map<String, FieldConflict> get conflicts => Map.unmodifiable(_conflicts);
  ModelCacheSnapshot? get snapshot => _snapshot;
  Map<String, dynamic>? _projection;
  VisitToken? _currentVisit;
  int _draftRevision = 0;
  Set<String>? _editsDuringSave;
  Completer<bool>? _pendingWrite;
  bool _disposed = false;
  int _readGeneration = 0;
  bool _isLoading = false;
  String? _loadError;
  String? _saveError;
  String? _refreshWarning;
  int _relatedGeneration = 0;
  bool _relatedStale = false;
  bool _relatedLoading = false;
  String? _relatedError;
  List<Map<String, dynamic>> _relatedRecords = const [];
  Object? _selectedRelatedId;
  List<Map<String, dynamic>> _relatedTables = const [];
  String? _relatedTableError;
  String? _relatedMapError;
  Object? _selectedRelatedTableId;
  List<Map<String, dynamic>> _relatedMaps = const [];
  Object? _selectedRelatedMapId;
  String _activePlacement = 'item';
  final _collectionViewPreferences = <String, Object>{};
  final _typeChoices = <String, Map<String, String>>{};

  /// Local choices survive layout changes and never mark the record dirty.
  Map<String, String> typeChoices(VisitToken visit, String field) =>
      visit == currentVisit ? _typeChoices.putIfAbsent(field, () => {}) : {};
  String _relatedGroup = 'mapx';
  bool _showRelatedTables = false;
  bool get showRelatedTables => _showRelatedTables;
  bool get showRelatedMaps => _relatedGroup == 'mapx';
  String get relatedGroup => _relatedGroup;
  bool get canOpenRelated {
    final row = selectedRecord;
    if ((_relatedQueryId == null &&
            _relatedMapQueryId == null &&
            _relatedTableQueryId == null) ||
        row == null) {
      return false;
    }
    final active = row['a'];
    return active != false && active != 0 && active != BigInt.zero;
  }

  StateHandle get handle => _handle;

  /// The Panel currently selected by focus, or the last selected Panel when
  /// focus is outside the Surface. This is independent of Back history.
  String? get activePanel => _activePanel;
  List<String> get recentPanels => List.unmodifiable(_panelHistory.reversed);
  bool get canGoBack => _panelHistory.length > (_path == null ? 0 : 1);
  bool get _live =>
      !_disposed && (_path == null || _router.lookup(_path) == _handle);
  bool get isLoading => _isLoading;
  String? get loadError => _loadError;
  String? get saveError => _saveError;
  String? get refreshWarning => _refreshWarning;
  bool get relatedLoading => _relatedLoading;
  String? get relatedError => _relatedError;
  String? get activeRelatedError => switch (_relatedGroup) {
    'mapx' => _relatedMapError,
    'tables' => _relatedTableError ?? _relatedError,
    _ => _relatedError,
  };
  List<Map<String, dynamic>> get relatedRecords => _relatedRecords;
  Object? get selectedRelatedId => _selectedRelatedId;
  List<Map<String, dynamic>> get relatedTables => _relatedTables;
  String? get relatedTableError => _relatedTableError;
  String? get relatedMapError => _relatedMapError;
  Object? get selectedRelatedTableId => _selectedRelatedTableId;
  List<Map<String, dynamic>> get relatedMaps => _relatedMaps;
  Object? get selectedRelatedMapId => _selectedRelatedMapId;
  String get activePlacement => _activePlacement;
  bool get canReturnFromRelated => _activePlacement != 'item';
  VisitToken? get currentVisit => _currentVisit;
  int get draftRevision => _draftRevision;
  bool get isSaving => _editsDuringSave != null;

  /// Outstanding write operation that must complete before closing.
  ///
  /// Remains set even after schema retirement clears the draft, ensuring
  /// exit coordination waits for the write to finish.
  Future<bool>? get pendingWrite => _pendingWrite?.future;

  bool get hasChanges => _draft?.isDirty ?? false;

  /// Sparse write keys for dispatch-time authorization, excluding identity.
  Set<String> get changedFields =>
      {...?_draft?.toJson().keys}..removeAll({'i', 'v'});
  List<Map<String, dynamic>> get records =>
      _snapshot?.root.rowsByCode ?? const [];
  Object? get selectedRecordId => _selectedRecordId;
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

  /// A panel definition may be reused in several independent placements.
  CollectionQuery collectionQuery(String placement) =>
      _collectionQueries[placement]?.query ?? const CollectionQuery();

  void setCollectionQuery(
    String placement,
    CollectionQuery query, {
    required bool related,
  }) {
    if (!_live || _isActive?.call() == false) return;
    _collectionQueries[placement] = (query: query, related: related);
    _notifyChange({'collection.$placement': query});
  }

  /// Get collection view preference for a panel ('auto' or mode code 1/2/3/4).
  /// Returns null if no preference has been set.
  Object? getCollectionViewPreference(String panelKey) {
    return _collectionViewPreferences[panelKey];
  }

  /// Initialize collection view preference from Panel definition without
  /// notifying. Called once when creating the Surface.
  void initializeCollectionViewPreference(String panelKey, Object defaultMode) {
    if (!_live) return;
    assert(
      defaultMode == 'auto' ||
          (defaultMode is int && CollectionViewMode.isValid(defaultMode)),
      'Default mode must be "auto" or a valid mode code (1, 2, 3, or 4)',
    );
    _collectionViewPreferences[panelKey] = defaultMode;
  }

  /// Set collection view preference for a panel and notify subscribers.
  void setCollectionViewPreference(String panelKey, Object preference) {
    if (!_live ||
        _isActive?.call() == false ||
        _collectionViewPreferences[panelKey] == preference) {
      return;
    }
    assert(
      preference == 'auto' ||
          (preference is int && CollectionViewMode.isValid(preference)),
      'Preference must be "auto" or a valid mode code (1, 2, 3, or 4)',
    );
    _collectionViewPreferences[panelKey] = preference;
    _notifyChange({'collectionView': preference});
  }

  /// Bind synchronously so registration failures reach the caller before
  /// it publishes the owner. Loading rows remains a separate operation.
  Future<void> initialize(String dataSource) {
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
    return Future<void>.value();
  }

  static bool _sameProjection(DataModel left, DataModel right) {
    if (left.meta.length != right.meta.length) return false;
    for (final (index, a) in left.meta.indexed) {
      final b = right.meta[index];
      if ((a.i, a.c, a.t, a.p, a.dt) != (b.i, b.c, b.t, b.p, b.dt)) {
        return false;
      }
    }
    return true;
  }

  void _handleCacheUpdate(ModelCacheSnapshot? snapshot) {
    if (!_live) return;
    final previousId = _selectedRecordId;
    final prior = _snapshot;
    _snapshot = snapshot;
    if (snapshot != null && !snapshot.isStale) {
      onProjection?.call(_modelId, snapshot.root);
    }
    if (snapshot != null &&
        !snapshot.isStale &&
        prior != null &&
        !_sameProjection(prior.root, snapshot.root) &&
        _currentVisit != null) {
      cancelEdit();
    }
    if (snapshot == null || snapshot.isStale) {
      // DbContext invalidates in-flight reads before publishing this event.
      _readGeneration++;
      _isLoading = false;
      if (snapshot != null && !isSaving) {
        // Retain the tab, selected IDs and draft. Discard old results and
        // outstanding requests until the owner projection has been refreshed.
        _relatedStale = _selectedRecordId != null;
        _relatedGeneration++;
        _relatedLoading = false;
        _relatedRecords = _relatedTables = _relatedMaps = const [];
        if (_isActive?.call() == true) scheduleMicrotask(resume);
      }
      if (snapshot == null) {
        _clearRelated();
        _selection = null;
        _selectedRecordId = null;
        _clearDraft();
        _loadError = _refreshWarning = null;
        if (_panelHistory.length > 1) _panelHistory.length = 1;
        _activePanel = _panelHistory.lastOrNull;
      }
    } else {
      _loadError = _refreshWarning = null;
      final id = _selectedRecordId;
      if (id != null) {
        // Keep the saved detail when an active-only list excludes that record.
        _selection = _rowFor(id) ?? _selection;
        if (_draft != null) reconcileSelection();
      }
    }
    _notifyChange({
      if (previousId != _selectedRecordId)
        'selectedRecordId': _selectedRecordId,
      if (snapshot == null) 'activePanel': activePanel,
      'snapshot': snapshot?.root,
      'revision': snapshot?.revision,
      'isStale': snapshot?.isStale,
    });
  }

  /// Reuse a valid publication. DbContext coalesces simultaneous refreshes.
  Future<void> load({bool force = false}) => _load(force: force);

  /// Refresh retained destinations after writes, including a second Surface
  /// whose root snapshot has already been refreshed by the first.
  void resume() {
    if (!_live || _isLoading || isSaving || _isActive?.call() == false) return;
    if (_snapshot == null || _snapshot!.isStale) {
      unawaited(load(force: true));
    } else if (_relatedStale) {
      unawaited(loadRelated());
    }
  }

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

      if (force &&
          !afterSave &&
          _live &&
          generation == _readGeneration &&
          _selectedRecordId != null &&
          (_panelHistory.length > 1 || _relatedStale)) {
        await loadRelated(force: true);
      }
    } catch (error) {
      if (_live && generation == _readGeneration) {
        if (error is ProjectionMismatch) onProjection?.call(_modelId, null);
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

  /// Reconcile a fresh root selection or an authorized point read. The
  /// Surface owner decides whether a missing list row needs a point read.
  void reconcileSelection({DataModel? verified}) {
    final id = _selectedRecordId;
    if (!_live || id == null || _snapshot?.isStale != false) return;
    final row = verified ?? _rowFor(id);
    if (row == null) return;
    if (!row.isSuccess ||
        row.modelId != _modelId ||
        row.data.length != 1 ||
        row.fieldByCode('i', 0) != id) {
      throw const FormatException('Mismatched selection');
    }
    _selection = row;
    final draft = _draft;
    if (draft?.cachedModel case final baseline?) {
      if (!_sameProjection(baseline, row)) {
        cancelEdit();
        return;
      }
    }
    if (isSaving) {
      // Success supplies its own new baseline. Failure must still reconcile
      // the last authorized row published while the write was pending.
      _refreshedDuringSave = true;
    } else if (draft != null) {
      final baseline = draft.cachedModel!.rowsByCode.single;
      final incoming = row.rowsByCode.single;
      if (!editedValuesEqual(baseline, incoming)) {
        final rebased = _dbContext.openForEdit(
          row,
          modelId: _modelId,
          recordId: id,
        );
        final changes = draft.toJson()
          ..remove('i')
          ..remove('v');
        for (final entry in changes.entries) {
          final key = entry.key;
          final local = entry.value;
          final previous = _conflicts.remove(key);
          final original = previous == null ? baseline[key] : previous.original;
          final remote = incoming[key];
          if (editedValuesEqual(local, remote)) continue;
          rebased.setField(key, local);
          if (!editedValuesEqual(original, remote)) {
            _conflicts[key] = (
              original: freezeEditedValue(original),
              local: freezeEditedValue(local),
              remote: freezeEditedValue(remote),
            );
          }
        }
        _draft = rebased;
        _projection = null;
        _draftRevision++;
        _notifyChange({
          'draftRevision': _draftRevision,
          'hasChanges': hasChanges,
        });
      }
    }
    if (verified != null) _notifyChange({'selectedRecord': selectedRecord});
  }

  void resolveConflict(
    String field,
    FieldConflict expected,
    VisitToken visit, {
    required bool useRemote,
  }) {
    if (!_live ||
        isSaving ||
        visit != _currentVisit ||
        _conflicts[field] != expected) {
      return;
    }
    _conflicts.remove(field);
    updateField(field, useRemote ? expected.remote : expected.local, visit);
  }

  /// Called only after the owner has verified absence or loss of access.
  void retireSelection(Object id) {
    if (!_live || id != _selectedRecordId) return;
    _selectedRecordId = null;
    _selection = null;
    _clearDraft();
    _clearRelated();
    returnToInitialPanel();
    _notifyChange({
      'selectedRecordId': null,
      'visitToken': null,
      'draft': null,
      'draftRevision': 0,
      'hasChanges': false,
      'isSaving': false,
    });
  }

  void selectRecord(Object recordId) {
    if (!_live) return;
    final row = _rowFor(recordId);
    if (_path != null && row == null) {
      throw StateError('Record $recordId is unavailable in this collection.');
    }
    _clearDraft();
    if (_selectedRecordId != recordId) _clearRelated();
    _selection = row;
    _selectedRecordId = row?.fieldByCode('i', 0) ?? recordId;
    _refreshWarning = null;
    _notifyChange({'selectedRecordId': _selectedRecordId});
    unawaited(loadRelated());
  }

  void _clearRelated({bool notify = true}) {
    _collectionQueries.removeWhere((_, entry) => entry.related);
    _relatedStale = false;
    _relatedGeneration++;
    _relatedLoading = false;
    _relatedError = null;
    _relatedRecords = const [];
    _selectedRelatedId = null;
    _relatedTables = const [];
    _relatedTableError = null;
    _relatedMapError = null;
    _selectedRelatedTableId = null;
    _relatedMaps = const [];
    _selectedRelatedMapId = null;
    _activePlacement = 'item';
    _relatedGroup = _relatedMapModelId == null ? 'fields' : 'mapx';
    _showRelatedTables = false;
    if (!notify) return;
    _notifyChange({
      'relatedRecords': null,
      'relatedMaps': null,
      'relatedLoading': false,
      'relatedError': null,
      'relatedMapError': null,
      'relatedGroup': _relatedGroup,
    });
  }

  /// Keep related reads out of the primary collection cache and draft.
  Future<void> loadRelated({bool force = false}) => _loadRelated(force: force);

  // RouteX can supply the verified destination. Load the other placement
  // independently so that a denied sibling never blocks an authorized route.
  Future<void> _loadRelated({
    bool force = false,
    List<Map<String, dynamic>>? verifiedMaps,
    List<Map<String, dynamic>>? verifiedItems,
  }) async {
    final query = _relatedQueryId;
    final group = _relatedModelId;
    final selected = _selectedRecordId;
    if (!_live ||
        selected == null ||
        (query == null &&
            _relatedMapQueryId == null &&
            _relatedTableQueryId == null)) {
      return;
    }
    if (!canOpenRelated) {
      _clearRelated();
      return;
    }
    _relatedStale = false;
    if (verifiedMaps != null) _relatedMaps = verifiedMaps;
    if (verifiedItems != null) _relatedRecords = verifiedItems;
    final generation = ++_relatedGeneration;
    bool current() =>
        _live &&
        generation == _relatedGeneration &&
        _selectedRecordId == selected;
    final domain = selectedRecord?['dxi'];
    bool visible(Map<String, dynamic> row) {
      final active = row['a'];
      return (domain == null || '${row['dxi']}' == '$domain') &&
          (!row.containsKey('a') ||
              active == true ||
              active == 1 ||
              active == BigInt.one);
    }

    // A different parent already cleared its results in selectRecord.
    // Keep authorized data available through a transient same-parent retry.
    _relatedTables = const [];
    _relatedTableError = null;
    _relatedMapError = null;
    _relatedLoading = true;
    _relatedError = null;
    _notifyChange({
      'relatedRecords': null,
      'relatedMaps': null,
      'relatedMapError': null,
      'relatedLoading': true,
      'relatedError': null,
    });
    try {
      var root = Map<String, dynamic>.from(selectedRecord ?? const {});
      if (!visible(root)) throw const FormatException('Invalid owner record.');
      final maps = verifiedMaps == null
          ? _loadMapRules(selected, domain, current)
          : Future<void>.value();
      if (verifiedItems != null) {
        await maps;
        if (!current()) return;
      } else if (readChildren case final read?) {
        Future<void> loadDirect() async {
          final result = await read(selected, force);
          if (!current()) return;
          onProjection?.call(result.modelId!, result);
          _relatedRecords = List.unmodifiable(result.rowsByCode.where(visible));
          _notifyChange({'relatedRecords': _relatedRecords});
        }

        await Future.wait([maps, loadDirect()]);
      } else {
        await maps;
        if (!current()) return;
        if (_relatedItemsQueryId != null) {
          await _loadRelatedItems(selected, domain, current);
        }
      }
      if (!current()) return;
      if (query != null && group != null) {
        _notifyChange({
          'relatedMaps': _relatedMaps,
          'relatedMapError': _relatedMapError,
        });
        final groups = await _dbContext.executeComposedQuery(
          queryId: query,
          op: {'i': selected},
          cache: false,
        );
        if (!current()) return;
        final fields = groups.where((item) => item.modelId == group).single;
        final model = groups.where((item) => item.modelId == _modelId).single;
        root = model.rowsByCode.single;
        final parent = _relatedParentField;
        if (!fields.isSuccess ||
            !model.isSuccess ||
            '${root['i']}' != '$selected' ||
            !visible(root) ||
            (parent != null && fields.columnIndexByCode(parent) < 0)) {
          throw const FormatException('Invalid related record group.');
        }
        _relatedRecords = List.unmodifiable(
          fields.rowsByCode.where(
            (row) =>
                visible(row) &&
                (parent == null || '${row[parent]}' == '$selected'),
          ),
        );
      }
      final tableQuery = _relatedTableQueryId;
      if (tableQuery != null) {
        _notifyChange({
          'relatedMaps': _relatedMaps,
          'relatedRecords': _relatedRecords,
        });
        try {
          var rawIds = root['txis'];
          if (rawIds is String) rawIds = engine.decodeJson(rawIds);
          if (rawIds is! List || rawIds.length > 1000) {
            throw const FormatException('Invalid related table IDs.');
          }
          final tables = <Map<String, dynamic>>[];
          for (final value in rawIds.toSet()) {
            final id = value is String ? BigInt.tryParse(value) : value;
            if (!(id is int && id > 0 || id is BigInt && id > BigInt.zero)) {
              throw const FormatException('Invalid table ID.');
            }
            final result = await _dbContext.executeQuery(
              queryId: tableQuery,
              op: {'i': id},
              cache: false,
            );
            if (!current()) return;
            if (!result.isSuccess ||
                result.modelId != _dbContext.modelQuery(tableQuery)?.modelId) {
              throw const FormatException('Invalid table result.');
            }
            tables.addAll(
              result.rowsByCode.where(
                (row) => '${row['i']}' == '$id' && visible(row),
              ),
            );
          }
          _relatedTables = List.unmodifiable(tables);
        } catch (error) {
          if (!current()) return;
          _relatedTableError = error is QueryFailure && error.accessDenied
              ? 'Access to related tables was denied.'
              : 'Could not load related tables.';
        }
      }
    } catch (error) {
      if (!current()) return;
      if (error is ProjectionMismatch ||
          error is QueryFailure && error.accessDenied) {
        _relatedRecords = const [];
      }
      if (error is ProjectionMismatch && _relatedItemsQueryId != null) {
        onProjection?.call(
          _dbContext.modelQuery(_relatedItemsQueryId)!.modelId,
          null,
        );
      }
      _relatedError = error is QueryFailure && error.accessDenied
          ? 'Access to related records was denied.'
          : 'Could not load related records.';
    } finally {
      if (current()) {
        if (!_relatedRecords.any((row) => row['i'] == _selectedRelatedId)) {
          _selectedRelatedId = null;
        }
        if (!_relatedTables.any((row) => row['i'] == _selectedRelatedTableId)) {
          _selectedRelatedTableId = null;
        }
        if (!_relatedMaps.any((row) => row['i'] == _selectedRelatedMapId)) {
          _selectedRelatedMapId = null;
        }
        _relatedLoading = false;
        _notifyChange({
          'relatedRecords': _relatedRecords,
          'relatedMaps': _relatedMaps,
          'relatedMapError': _relatedMapError,
          'relatedLoading': false,
          'relatedError': _relatedError,
        });
      }
    }
  }

  // Only usable MapX rules contribute to the persisted FieldX preview.
  // Apply that same eligibility in both directions.
  Set<String> _mappedColumns(Map<String, dynamic>? field) {
    var raw = field?['cxis'];
    if (raw is String) raw = engine.decodeJson(raw);
    if (raw is! Iterable) {
      throw const FormatException('Invalid mapped column IDs.');
    }
    final ids = <String>{};
    for (final value in raw) {
      final id = BigInt.tryParse('$value');
      if (id == null || id <= BigInt.zero) {
        throw const FormatException('Invalid mapped column ID.');
      }
      ids.add('$id');
    }
    return ids;
  }

  Future<void> _loadRelatedItems(
    Object selected,
    Object? domain,
    bool Function() current,
  ) async {
    try {
      final rows = await _readRelatedItems(
        selected,
        selectedRecord,
        domain,
        _relatedMapError == null ? _relatedMaps : null,
        current,
        observe: true,
      );
      if (!current()) return;
      _relatedRecords = rows;
      _relatedError = null;
    } catch (error) {
      if (!current()) return;
      _relatedRecords = const [];
      if (error is ProjectionMismatch) {
        onProjection?.call(
          _dbContext.modelQuery(_relatedItemsQueryId!)!.modelId,
          null,
        );
      }
      _relatedError = error is QueryFailure && error.accessDenied
          ? 'Access to related records was denied.'
          : 'Could not load related records.';
    }
  }

  Future<List<Map<String, dynamic>>> _readRelatedItems(
    Object selected,
    Map<String, dynamic>? selectedRecord,
    Object? domain,
    List<Map<String, dynamic>>? maps,
    bool Function() current, {
    required bool observe,
  }) async {
    final query = _relatedItemsQueryId!;
    final kind = _relatedItemsKind!;
    bool visible(Map<String, dynamic> row) =>
        (domain == null || '${row['dxi']}' == '$domain') &&
        (row['a'] == true || row['a'] == 1 || row['a'] == BigInt.one);
    final rows = <String, Map<String, dynamic>>{};
    Future<void> read(
      Map<String, dynamic> op,
      bool Function(Map<String, dynamic>) matches,
    ) async {
      final result = await _dbContext.executeQuery(
        queryId: query,
        op: op,
        cache: false,
      );
      if (!current()) return;
      if (!result.isSuccess ||
          result.modelId != _dbContext.modelQuery(query)?.modelId) {
        throw const FormatException('Invalid related items result.');
      }
      if (observe) onProjection?.call(result.modelId!, result);
      for (final row in result.rowsByCode) {
        if (visible(row) && matches(row)) rows['${row['i']}'] = row;
      }
    }

    if (kind == 'table_columns' || kind == 'model_fields') {
      final parent = kind == 'table_columns' ? 'txi' : 'mxi';
      await read({parent: selected}, (row) => '${row[parent]}' == '$selected');
    } else {
      final ids = <String, Set<String>>{};
      if (kind == 'field_columns') {
        for (final id in _mappedColumns(selectedRecord)) {
          ids[id] = {};
        }
      } else {
        if (maps == null) {
          throw const FormatException('MapX rules unavailable.');
        }
        for (final map in maps.where((row) => '${row['mpx']}' == '973000')) {
          var options = map['options'];
          if (options is String) options = engine.decodeJson(options);
          if (options is! Map || options['pairs'] is! List) continue;
          for (final pair in options['pairs'] as List) {
            if (pair is Map && '${pair['column']}' == '$selected') {
              final id = BigInt.tryParse('${pair['field']}');
              if (id != null && id > BigInt.zero) {
                ids.putIfAbsent('$id', () => {}).add('${map['x2']}');
              }
            }
          }
        }
      }
      for (final entry in ids.entries) {
        final id = BigInt.parse(entry.key);
        await read(
          {'i': id},
          (row) =>
              '${row['i']}' == entry.key &&
              (kind != 'column_fields' ||
                  (entry.value.contains('${row['mxi']}') &&
                      _mappedColumns(row).contains('$selected'))),
        );
        if (!current()) return const [];
      }
    }
    if (!current()) return const [];
    return List.unmodifiable(rows.values);
  }

  Future<void> _loadMapRules(
    Object selected,
    Object? domain,
    bool Function() current,
  ) async {
    final query = _relatedMapQueryId;
    final model = _relatedMapModelId;
    if (query == null || model == null) return;
    try {
      final rows = await _readMapRules(
        selected,
        selectedRecord,
        domain,
        current,
        observe: true,
      );
      if (!current()) return;
      _relatedMaps = rows;
      _relatedMapError = null;
      _notifyChange({'relatedMaps': _relatedMaps});
    } catch (error) {
      if (!current()) return;
      if (error is ProjectionMismatch ||
          error is QueryFailure && error.accessDenied ||
          error is FormatException) {
        _relatedMaps = const [];
      }
      if (error is ProjectionMismatch) onProjection?.call(model, null);
      _relatedMapError = error is QueryFailure && error.accessDenied
          ? 'Access to MapX rules was denied.'
          : error is FormatException && error.message.contains('1000 row limit')
          ? 'MapX reached the 1000 row read limit; the list may be incomplete.'
          : 'Could not load MapX rules.';
    }
  }

  Future<List<Map<String, dynamic>>> _readMapRules(
    Object selected,
    Map<String, dynamic>? selectedRecord,
    Object? domain,
    bool Function() current, {
    required bool observe,
  }) async {
    final query = _relatedMapQueryId!;
    final model = _relatedMapModelId!;
    final ownerKind = _relatedMapOwnerKind ?? 'model';
    final sharedFilter = {'limit': 1000, 'active_only': true, 'dxi': ?domain};
    final parentId = switch (ownerKind) {
      'field' => selectedRecord?['mxi'],
      'column' => selectedRecord?['txi'],
      _ => null,
    };
    if ((ownerKind == 'field' || ownerKind == 'column') && parentId == null) {
      throw const FormatException('Missing parent for MapX lookup.');
    }
    final explicitQueryMapIds = ownerKind == 'query'
        ? _selectedQueryMapXIds().toSet()
        : const <Object>{};
    // Query 215 combines filters with AND. Read each possible reference
    // independently, then validate its scope and merge by exact MapX ID.
    Map<String, dynamic> contains(String key, Object value) => {
      ...sharedFilter,
      'options_contains': {key: value},
    };
    Map<String, dynamic> pair(String array, String key) => contains(array, [
      {key: selected},
    ]);
    final operations = switch (ownerKind) {
      'field' => [
        contains('fields', [selected]),
        for (final key in ['x1_field', 'x2_field']) pair('field_pairs', key),
        pair('pairs', 'field'),
      ],
      'column' => [
        contains('columns', [selected]),
        for (final key in ['x1_column', 'x2_column']) pair('column_pairs', key),
        for (final key in [
          'x1_column',
          'bridge_x1_column',
          'x2_column',
          'bridge_x2_column',
        ])
          pair('bridge_pairs', key),
        contains('column', selected),
        pair('pairs', 'column'),
      ],
      _ => [
        {'x1': selected, ...sharedFilter},
        {'x2': selected, ...sharedFilter},
        if (ownerKind == 'table') contains('bridge_table', selected),
        for (final id in explicitQueryMapIds) {'i': id, ...sharedFilter},
      ],
    };
    final results = await Future.wait([
      for (final op in operations)
        _dbContext.executeQuery(queryId: query, op: op, cache: false),
    ]);
    if (!current()) return const [];
    final unique = <String, Map<String, dynamic>>{};
    for (final result in results) {
      if (!result.isSuccess || result.modelId != model) {
        throw const FormatException('Invalid MapX query result.');
      }
      if (observe) onProjection?.call(model, result);
      for (final row in result.rowsByCode) {
        if (!MapXOwnerMatcher.references(
              row,
              selected,
              ownerKind,
              parentId: parentId,
              explicitMapIds: explicitQueryMapIds,
            ) ||
            !_visibleMapXRow(row, domain)) {
          continue;
        }
        final id = BigInt.tryParse('${row['i']}');
        if (id == null || id <= BigInt.zero) {
          throw const FormatException('Invalid MapX rule ID.');
        }
        unique[id.toString()] = row;
      }
    }
    if (results.any((result) => result.rowsByCode.length >= 1000)) {
      throw const FormatException('MapX results exceed the 1000 row limit.');
    }
    final rows = unique.values.toList()
      ..sort(
        (left, right) =>
            BigInt.parse('${left['i']}')
                .compareTo(BigInt.parse('${right['i']}')),
      );
    return List.unmodifiable(rows);
  }

  Iterable<Object> _selectedQueryMapXIds() {
    Object? ids = selectedRecord?['mapx_ids'];
    if (ids is String) {
      try {
        ids = engine.decodeJson(ids);
      } on FormatException {
        return const [];
      }
    }
    if (ids is! Iterable) return const [];
    return [
      for (final value in ids)
        if (value is int && value > 0 || value is BigInt && value > BigInt.zero)
          value,
    ];
  }

  bool _visibleMapXRow(Map<String, dynamic> row, Object? domain) {
    final active = row['a'];
    return (domain == null || '${row['dxi']}' == '$domain') &&
        (active == true || active == 1 || active == BigInt.one);
  }

  /// Opening an empty group is valid and never changes the edit visit.
  void openRelated({String? group}) {
    if (!_live ||
        !canOpenRelated ||
        (group != null &&
            !{'mapx', 'fields', 'tables', 'columns'}.contains(group)) ||
        (group == 'fields' &&
            _relatedQueryId == null &&
            !{'column_fields', 'model_fields'}.contains(_relatedItemsKind)) ||
        (group == 'columns' &&
            !{'table_columns', 'field_columns'}.contains(_relatedItemsKind)) ||
        (group == 'tables' && _relatedTableQueryId == null) ||
        (group == 'mapx' &&
            (_relatedMapModelId == null || _relatedMapQueryId == null))) {
      return;
    }
    _relatedGroup = group ?? (_relatedMapQueryId == null ? 'fields' : 'mapx');
    _showRelatedTables = _relatedGroup == 'tables';
    _activePlacement = 'related.$_relatedGroup';
    _notifyChange({
      'relatedGroup': _relatedGroup,
      'activePlacement': _activePlacement,
    });
  }

  void selectRelatedRecord(Object? id, {String? group}) {
    final selectedGroup = group ?? _relatedGroup;
    final rows = switch (selectedGroup) {
      'mapx' => _relatedMaps,
      'tables' => _relatedTables,
      _ => _relatedRecords,
    };
    if (!_live || id == null || !rows.any((row) => row['i'] == id)) return;
    if (selectedGroup == 'tables') {
      _selectedRelatedTableId = id;
    } else if (selectedGroup == 'mapx') {
      _selectedRelatedMapId = id;
    } else {
      _selectedRelatedId = id;
    }
    openRelated(group: selectedGroup);
  }

  void returnFromRelated() {
    if (!_live || !canReturnFromRelated) return;
    _activePlacement = 'item';
    _notifyChange({'activePlacement': _activePlacement});
  }

  /// Use the selected positional row directly. No point query is needed for
  /// the registered record Surface whose collection projects the form fields.
  Future<void> startEdit() async {
    if (!_live || _writeQueryId == null) return;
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
    if (!_live || _writeQueryId == null) return;
    _clearRelated();
    final hadSelection = _selectedRecordId != null;
    _selection = null;
    _selectedRecordId = null;
    _beginVisit(
      _dbContext.openForCreate(modelId: _modelId),
      selectionChanged: hadSelection,
    );
  }

  void _beginVisit(
    RecordX draft, {
    bool selectionChanged = false,
    bool notify = true,
  }) {
    _clearDraft();
    _draft = draft;
    _currentVisit = VisitToken.generate();
    _refreshWarning = null;
    if (!notify) return;
    _notifyChange({
      if (selectionChanged) 'selectedRecordId': _selectedRecordId,
      'draft': _draft,
      'visitToken': _currentVisit,
      'draftRevision': _draftRevision,
    });
  }

  void updateField(String fieldCode, dynamic value, VisitToken visitToken) {
    final draft = _draft;
    if (!_live || draft == null || _currentVisit != visitToken) return;
    _typeChoices.remove(fieldCode);
    draft.setField(fieldCode, value);
    final conflict = _conflicts[fieldCode];
    if (conflict != null) {
      if (editedValuesEqual(value, conflict.remote)) {
        _conflicts.remove(fieldCode);
      } else {
        _conflicts[fieldCode] = (
          original: conflict.original,
          local: freezeEditedValue(value),
          remote: conflict.remote,
        );
      }
    }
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
  /// The result reports write success even if a new visit superseded this
  /// one. A Workspace waiting to exit cannot rely on the current saveError.
  Future<bool> save(
    int capturedRevision, {
    void Function(Object)? onFailure,
  }) async {
    if (!_live ||
        _writeQueryId == null ||
        _pendingWrite != null ||
        isSaving ||
        _conflicts.isNotEmpty ||
        capturedRevision != _draftRevision) {
      return false;
    }
    final pending = _pendingWrite = Completer<bool>();
    var success = false;
    try {
      success = await _submit(capturedRevision, onFailure);
      return success;
    } finally {
      if (identical(pending, _pendingWrite)) _pendingWrite = null;
      pending.complete(success);
      _notifyChange({'pendingWrite': false});
    }
  }

  Future<bool> _submit(
    int capturedRevision,
    void Function(Object)? onFailure,
  ) async {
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
      final write = _dbContext.saveChanges(draft, queryId: _writeQueryId!);
      _notifyChange({'isSaving': true});
      saved = await write;
      if (!saved.isSuccess ||
          saved.modelId != _modelId ||
          saved.fieldByCode('i', 0) == null) {
        throw const FormatException('Invalid saved record.');
      }
      if (!current()) return true;
    } catch (error) {
      if (!current()) return false;
      _editsDuringSave = null;
      _saveError = 'Save failed: $error';
      if (_refreshedDuringSave) {
        _refreshedDuringSave = false;
        reconcileSelection(verified: _selection);
      }
      // Only the owner of this live visit can interpret a service rejection.
      // Access revocation applies even when typing advanced the revision.
      if (capturedRevision == _draftRevision ||
          error is QueryFailure && error.accessDenied) {
        onFailure?.call(error);
      }
      _notifyChange({'isSaving': false, 'saveError': _saveError});
      if (_path == null) rethrow;
      return false;
    }

    final previousId = _selectedRecordId;
    _refreshedDuringSave = false;
    _selection = saved;
    _selectedRecordId = saved.fieldByCode('i', 0);
    unawaited(loadRelated());
    _editsDuringSave = null;
    if (_draftRevision == capturedRevision) {
      _clearDraft();
      if (_path != null && canGoBack) {
        _panelHistory.removeLast();
        _activePanel = _panelHistory.lastOrNull;
      }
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
      if (previousId != _selectedRecordId)
        'selectedRecordId': _selectedRecordId,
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
    return true;
  }

  void _clearDraft() {
    _conflicts.clear();
    _refreshedDuringSave = false;
    _typeChoices.clear();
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
    _activePanel = panelKey;
    _notifyChange({'activePanel': panelKey});
  }

  /// Make a visible Panel active when it receives focus or a pointer action.
  /// This does not change navigation history.
  void activatePanel(String panelKey) {
    if (_activePanel == panelKey) return;
    _activePanel = panelKey;
    _notifyChange({'activePanel': panelKey});
  }

  /// Return to the collection before starting a new selection or creation.
  void returnToInitialPanel() {
    final historyChanged = _panelHistory.length > 1;
    if (historyChanged) _panelHistory.removeRange(1, _panelHistory.length);
    final next = _panelHistory.lastOrNull;
    final activeChanged = _activePanel != next;
    _activePanel = next;
    _refreshWarning = null;
    if (!historyChanged && !activeChanged) return;
    _notifyChange({'activePanel': activePanel});
  }

  bool goBack() {
    if (!canGoBack) return false;
    _panelHistory.removeLast();
    _activePanel = _panelHistory.lastOrNull;
    _refreshWarning = null;
    _notifyChange({'activePanel': activePanel});
    return true;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _relatedGeneration++;
    _cacheSubscription?.close();
    _cacheSubscription = null;
    _snapshot = null;
    _selection = null;
    _collectionViewPreferences.clear();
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
