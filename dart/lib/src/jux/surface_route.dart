part of 'surface_controller.dart';

/// An exact, scope-checked row. A route prepares its dependent data before
/// changing the live selection or discarding any draft.
final class RouteSelection {
  RouteSelection._(this._owner, this._snapshot, this._row);
  final SurfaceController _owner;
  final ModelCacheSnapshot _snapshot;
  final DataModel _row;
  late final Map<String, dynamic> record = Map.unmodifiable(
    _row.rowsByCode.single,
  );
  Object get id => record['i'] as Object;

  bool get current =>
      _owner._live &&
      identical(_owner.snapshot, _snapshot) &&
      !_snapshot.isStale &&
      !_owner.isLoading &&
      _owner.pendingWrite == null;

  /// Reuse the same scoped relationship readers as ordinary selection. Their
  /// results stay private to this attempt until the final permission check.
  Future<PreparedNavigation?> prepare(
    String placement,
    CollectionQuery query,
    bool Function() stillCurrent,
  ) async {
    final o = _owner;
    bool valid() => current && stillCurrent();
    if (!valid() ||
        !const {'inspection', 'form', 'related', 'mapx'}.contains(placement)) {
      return null;
    }
    final reuse =
        placement == 'form' &&
        o.currentVisit != null &&
        o.selectedRecordId == id;
    RecordX? draft;
    if (placement == 'form' && !reuse) {
      if (o._writeQueryId == null) return null;
      draft = o._dbContext.openForEdit(_row, modelId: o._modelId, recordId: id);
    }
    List<Map<String, dynamic>>? maps, items;
    // Only the inverse Column → Fields mapping depends on MapX.
    if (placement == 'mapx' ||
        placement == 'related' && o._relatedItemsKind == 'column_fields') {
      maps = await o._readMapRules(
        id,
        record,
        record['dxi'],
        valid,
        observe: false,
      );
      if (!valid()) return null;
    }
    if (placement == 'related') {
      items = await o._readRelatedItems(
        id,
        record,
        record['dxi'],
        maps,
        valid,
        observe: false,
      );
      if (!valid()) return null;
    }
    return PreparedNavigation._(
      this,
      valid,
      placement,
      query,
      reuse,
      draft,
      maps,
      items,
    );
  }
}

/// Fully resolved state. Applying this does no asynchronous selection or edit.
final class PreparedNavigation {
  PreparedNavigation._(
    this._selection,
    this._valid,
    this._placement,
    this._query,
    this._reuse,
    this._draft,
    this._maps,
    this._items,
  );
  final RouteSelection _selection;
  final bool Function() _valid;
  final String _placement;
  final CollectionQuery _query;
  final bool _reuse;
  final RecordX? _draft;
  final List<Map<String, dynamic>>? _maps, _items;

  /// Verify the pending visit before publishing either history.
  bool apply(void Function() activate) {
    if (!_valid()) return false;
    activate();
    final owner = _selection._owner;
    final id = _selection.id;
    final changed = owner.selectedRecordId != id;
    if (changed) owner._clearRelated(notify: false);
    if (!_reuse) {
      final draft = _draft;
      if (draft == null) {
        owner._clearDraft();
      } else {
        owner._beginVisit(draft, notify: false);
      }
    }
    owner._selection = _selection._row;
    owner._selectedRecordId = id;
    owner._refreshWarning = null;
    owner._collectionQueries['collection'] = (query: _query, related: false);
    owner._panelHistory
      ..clear()
      ..addAll([
        'collection',
        'inspection',
        if (_placement != 'inspection') _placement,
      ]);
    owner._activePanel = _placement;
    if (changed || owner._relatedStale || _maps != null || _items != null) {
      unawaited(
        owner._loadRelated(
          force: _maps != null,
          verifiedMaps: _maps,
          verifiedItems: _items,
        ),
      );
    }
    owner._router.notify(owner.handle, owner);
    return true;
  }
}

extension SurfaceNavigation on SurfaceController {
  /// A successful point read must agree with the exact active collection row.
  /// Never use a stale list, a visible row index or a previous selection.
  Future<RouteSelection?> resolveRecord(Object id) async {
    final source = snapshot;
    final expected = _rowFor(id);
    if (!_live ||
        isLoading ||
        source == null ||
        source.isStale ||
        expected == null ||
        loadError != null ||
        pendingWrite != null) {
      return null;
    }
    final row = await _dbContext.fetchRecord(modelId: _modelId, recordId: id);
    if (!_live ||
        !identical(snapshot, source) ||
        !row.isSuccess ||
        row.modelId != _modelId ||
        !SurfaceController._sameProjection(expected, row) ||
        !editedValuesEqual(expected.rowsByCode.single, row.rowsByCode.single)) {
      return null;
    }
    return RouteSelection._(this, source, row);
  }
}
