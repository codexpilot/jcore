part of 'panel_session.dart';

enum ComparisonSide { a, b }

enum ComparisonChoice { compare, first, second, cancel }

/// The presentation chooses whether to enter Compare. JCore checks both
/// identities before prompting and again after an asynchronous decision.
typedef ChooseComparison = Future<ComparisonChoice> Function(
  PanelSurface surface,
  Object first,
  Object second,
);

final class ComparisonPair {
  ComparisonPair._(RecordPanels editor, {bool seed = true}) {
    RecordPanels create(ComparisonSide side) => RecordPanels._(
      editor.session,
      editor.destination,
      editor.surface,
      primary: editor,
      side: side,
    );
    a = create(ComparisonSide.a);
    try {
      b = create(ComparisonSide.b);
    } catch (_) {
      a._dispose();
      rethrow;
    }
    final selected = seed ? editor.owner.selectedRecordId : null;
    ready = Future.wait([a.ready, b.ready]).then((_) {
      if (selected == null ||
          !a.available ||
          a._disposed ||
          !a._routeBinding('collection', 'select')) {
        return;
      }
      // Use only a row from this owner's authorized snapshot, never the draft.
      final index = a
          .collection('collection')
          .rows
          .indexWhere((r) => r['i'] == selected);
      if (index < 0) return;
      a.owner.setCollectionQuery(
        'collection',
        const CollectionQuery().atPage(index ~/ CollectionQuery.pageSize),
        related: false,
      );
      a.owner.selectRecord(selected);
    });
  }

  late final RecordPanels a, b;
  late final Future<void> ready;
  List<RecordPanels> get sides => [a, b];

  void resume() {
    for (final side in sides) {
      side.owner.resume();
    }
  }

  void _dispose() {
    a._dispose();
    b._dispose();
  }
}

extension ComparisonRoutes on DomainPanelSession {
  String? get comparisonPath {
    final pair = active._pair;
    if (pair == null ||
        !pair.sides.every(
          (side) =>
              side.available &&
              side.owner.selectedRecordId != null &&
              side._routeBinding('collection', 'select'),
        )) {
      return null;
    }
    return document.routes.find(destination, RouteIntent.compare)?.path({
      'id': pair.a.owner.selectedRecordId!,
      'other': pair.b.owner.selectedRecordId!,
    });
  }

  Future<RouteOutcome> _openComparison(
    RouteMatch match,
    RecordPanels target,
    bool Function() unchanged, {
    required ChooseComparison? choose,
    required bool Function(PanelSurface)? fits,
    required bool Function(String)? comparing,
    required Future<bool> Function()? confirmReveal,
    required Future<bool> Function()? confirmDiscard,
    required bool Function()? stillCurrent,
  }) async {
    final first = match.arguments['id']!;
    final second = match.arguments['other']!;
    final surface = target.surface;
    final caller = active;
    final original = target._pair;
    final wasComparing = comparing?.call(surface.key) ?? false;
    final pair = original ?? ComparisonPair._(target, seed: false);
    if (original == null) _pendingComparison = pair;
    bool current() =>
        unchanged() &&
        target._pair == original &&
        (comparing?.call(surface.key) ?? false) == wasComparing;
    try {
      await pair.ready;
      if (!current()) return RouteOutcome.superseded;
      final sides = pair.sides;
      final ids = [first, second];
      final stamps = [for (final side in sides) side._routeStamp];
      bool valid() =>
          current() &&
          sides.indexed.every(
            (e) =>
                e.$2._routeStamp == stamps[e.$1] &&
                e.$2.available &&
                e.$2._routeBinding('collection', 'select'),
          ) &&
          target._allowsRoute(RouteIntent.compare);
      RouteOutcome failure() =>
          current() &&
              sides.indexed.every((e) => e.$2._routeStamp == stamps[e.$1])
          ? RouteOutcome.unavailable
          : RouteOutcome.superseded;
      Future<bool> verify() async {
        if (!valid()) return false;
        final rows = await Future.wait([
          for (final (index, side) in sides.indexed)
            side.owner.resolveRecord(ids[index]),
        ]);
        return valid() && rows.every((row) => row?.current == true);
      }

      if (!await verify()) return failure();
      final reuse =
          caller == target && wasComparing && (fits?.call(surface) ?? true);
      if (!reuse) {
        final choice =
            await choose?.call(surface, first, second) ??
            ComparisonChoice.cancel;
        if (!valid()) return failure();
        if (choice == ComparisonChoice.cancel) return RouteOutcome.canceled;
        if (choice != ComparisonChoice.compare) {
          final inspect = document.routes.find(
            target.destination,
            RouteIntent.inspect,
          );
          if (inspect == null) return RouteOutcome.unavailable;
          return await openRoute(
            inspect.path({
              'id': choice == ComparisonChoice.first ? first : second,
            }),
            confirmReveal: confirmReveal,
            confirmDiscard: confirmDiscard,
            comparing: comparing,
            stillCurrent: stillCurrent,
          );
        }
      }
      if (fits?.call(surface) == false) return RouteOutcome.unavailable;
      final queries = <CollectionQuery>[];
      var revealed = false;
      for (final (index, side) in sides.indexed) {
        final keys = surface.placements['collection']!.content.definition.fields
            .map((f) => f.key);
        var query = side.owner.collectionQuery('collection');
        int find() => query
            .apply(side.owner.records, keys)
            .indexWhere((r) => r['i'] == ids[index]);
        var at = find();
        if (at < 0) {
          if (!revealed) {
            final reveal = await confirmReveal?.call() ?? false;
            if (!valid()) return failure();
            if (!reveal) return RouteOutcome.canceled;
            revealed = true;
          }
          query = query.withFilter('');
          at = find();
          if (at < 0) return RouteOutcome.unavailable;
        }
        queries.add(query.atPage(at ~/ CollectionQuery.pageSize));
      }
      if ((!reuse || revealed) && !await verify()) return failure();
      if (!valid() || fits?.call(surface) == false) return failure();
      // All reads, guards and presentation decisions precede both selections.
      _activating = true;
      try {
        _pendingComparison = null;
        target._pair = pair;
        if (target != caller) {
          _preparing.remove(target.destination);
          _open[target.destination] = target;
          _history.add(caller.destination);
          _active = target;
        }
        _actionRevision++;
        for (final (index, side) in sides.indexed) {
          side.owner.setCollectionQuery(
            'collection',
            queries[index],
            related: false,
          );
          if (side.owner.selectedRecordId != ids[index]) {
            side.owner.selectRecord(ids[index]);
          }
        }
        if (target.model == 'tablex') unawaited(loadTableColumnCounts());
      } finally {
        _activating = false;
      }
      router.notify(handle, this);
      return RouteOutcome.opened;
    } finally {
      if (_pendingComparison == pair) {
        _pendingComparison = null;
        pair._dispose();
      }
    }
  }
}
