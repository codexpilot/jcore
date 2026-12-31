part of 'panel_session.dart';

enum RouteOutcome { opened, unavailable, canceled, superseded }

/// The Workspace owns destination navigation. The Surface owns the stack
/// inside one destination. Both ordinary dock switches and routes use the
/// same retained instances.
extension PanelRoutes on DomainPanelSession {
  void _releasePreparation() {
    _pendingComparison?._dispose();
    _pendingComparison = null;
    for (final editor in _preparing.values) {
      editor._dispose();
    }
    _preparing.clear();
  }

  void _cancelRoutes() {
    _routeRevision++;
    _releasePreparation();
  }

  RecordPanels _prepareDestination(String key) {
    final existing = _open[key];
    if (existing != null) return existing;
    return _preparing.putIfAbsent(key, () {
      final target = document.workspace.destinations.singleWhere(
        (d) => d.id == key,
      );
      return RecordPanels._(this, key, document.surfaces[target.viewKey]!);
    });
  }

  String? get recordPath {
    final id = active.owner.selectedRecordId;
    if (id == null ||
        !active.available ||
        !active._allowsRoute(RouteIntent.inspect)) {
      return null;
    }
    return document.routes.find(destination, RouteIntent.inspect)?.path({
      'id': id,
    });
  }

  Future<RouteOutcome> openRoute(
    String path, {
    Future<bool> Function()? confirmReveal,
    Future<bool> Function()? confirmDiscard,
    bool Function(String surface)? comparing,
    ChooseComparison? chooseComparison,
    bool Function(PanelSurface)? comparisonFits,
    bool Function()? stillCurrent,
  }) async {
    if (!live || _leaving || _activating) return RouteOutcome.unavailable;
    _cancelRoutes();
    final request = _routeRevision;
    final match = document.routes.match(path);
    if (match == null) return RouteOutcome.unavailable;
    final route = match.route;
    final caller = active;
    final policy = actionRevision;
    final origin = caller._routeStamp;
    final targetKey = route.childDestination ?? route.destination;
    bool current() =>
        live &&
        !_leaving &&
        request == _routeRevision &&
        actionRevision == policy &&
        caller == _active &&
        (stillCurrent?.call() ?? true);
    RouteOutcome failure() =>
        current() ? RouteOutcome.unavailable : RouteOutcome.superseded;
    try {
      final parent = _prepareDestination(route.destination);
      final target = _prepareDestination(targetKey);
      bool permitted() =>
          (route.intent == RouteIntent.compare ||
              comparing?.call(caller.surface.key) != true &&
                  comparing?.call(parent.surface.key) != true &&
                  comparing?.call(target.surface.key) != true) &&
          parent._allowsRoute(route.intent) &&
          (target == parent || target._allowsRoute(RouteIntent.inspect));
      if (!permitted()) return RouteOutcome.unavailable;
      final involved = {parent, target};
      final pending = {for (final e in involved) e: ?e.owner.pendingWrite};
      final before = {for (final e in involved) e: e._routeStamp};
      for (final write in pending.values) {
        if (!await write || !current()) return failure();
      }
      await Future.wait(involved.map((e) => e.ready));
      if (!current()) return RouteOutcome.superseded;
      if (!pending.containsKey(caller) && caller._routeStamp != origin) {
        return RouteOutcome.superseded;
      }
      for (final e in involved) {
        if (e._disposed ||
            !e.available ||
            e.owner.loadError != null ||
            e.owner.isLoading) {
          return RouteOutcome.unavailable;
        }
        if (_open[e.destination] == e &&
            !pending.containsKey(e) &&
            e._routeStamp != before[e]) {
          return RouteOutcome.superseded;
        }
      }
      final stamps = {
        for (final e in {caller, ...involved}) e: e._routeStamp,
      };
      bool unchanged() =>
          current() &&
          stamps.entries.every(
            (entry) =>
                !entry.key._disposed && entry.value == entry.key._routeStamp,
          );
      bool allowed() => unchanged() && permitted();
      RouteOutcome changed() =>
          unchanged() ? RouteOutcome.unavailable : RouteOutcome.superseded;
      if (!allowed()) return changed();

      if (route.intent == RouteIntent.compare) {
        return await _openComparison(
          match,
          target,
          unchanged,
          choose: chooseComparison,
          fits: comparisonFits,
          comparing: comparing,
          confirmReveal: confirmReveal,
          confirmDiscard: confirmDiscard,
          stillCurrent: stillCurrent,
        );
      }

      Future<RouteSelection?> verify() async {
        final root = await parent.owner.resolveRecord(match.arguments['id']!);
        if (root == null || !allowed()) return null;
        if (route.intent != RouteIntent.child) return root;
        final child = await target.owner.resolveRecord(
          match.arguments['child']!,
        );
        final field =
            parent.surface.placements['related']!.relationship!.field!;
        if (!root.current || child == null || child.record[field] != root.id) {
          return null;
        }
        return child;
      }

      final owner = target.owner;
      final placement = switch (route.intent) {
        RouteIntent.collection => 'collection',
        RouteIntent.edit => 'form',
        RouteIntent.rules => 'mapx',
        RouteIntent.related => 'related',
        _ => 'inspection',
      };
      final selection = placement == 'collection' ? null : await verify();
      if (!allowed() || placement != 'collection' && selection == null) {
        return changed();
      }
      var query = owner.collectionQuery('collection');
      var prompted = false;
      if (selection != null) {
        final keys = target
            .surface
            .placements['collection']!
            .content
            .definition
            .fields
            .map((f) => f.key);
        int index() => query
            .apply(owner.records, keys)
            .indexWhere((row) => row['i'] == selection.id);
        var at = index();
        if (at < 0) {
          final reveal = await confirmReveal?.call() ?? false;
          if (!allowed()) return changed();
          if (!reveal) return RouteOutcome.canceled;
          prompted = true;
          query = query.withFilter('');
          at = index();
          if (at < 0) return RouteOutcome.unavailable;
        }
        query = query.atPage(at ~/ CollectionQuery.pageSize);
      }
      final reuse =
          placement == 'form' &&
          owner.selectedRecordId == selection?.id &&
          owner.currentVisit != null;
      if (!reuse && owner.hasChanges) {
        final discard = await confirmDiscard?.call() ?? false;
        if (!allowed()) return changed();
        if (!discard) return RouteOutcome.canceled;
        prompted = true;
      }
      PreparedNavigation? navigation;
      if (selection != null) {
        final verified = prompted ? await verify() : selection;
        if (verified == null || !allowed()) return changed();
        navigation = await verified.prepare(placement, query, allowed);
        if (navigation == null) return changed();
      }

      // No await separates the final checks from publication.
      void publish() {
        if (target != caller) {
          _preparing.remove(targetKey);
          _open[targetKey] = target;
          _history.add(caller.destination);
          _active = target;
        }
        _actionRevision++;
        target.notice = null;
      }

      _activating = true;
      try {
        if (navigation != null) {
          if (!navigation.apply(publish)) return changed();
        } else {
          if (!allowed()) return changed();
          publish();
          if (owner.currentVisit != null) owner.cancelEdit();
          owner.returnToInitialPanel();
        }
        if (target.model == 'tablex') unawaited(loadTableColumnCounts());
      } finally {
        _activating = false;
      }
      router.notify(handle, this);
      return RouteOutcome.opened;
    } on Exception {
      return failure();
    } on StateError {
      return failure();
    } finally {
      if (request == _routeRevision) _releasePreparation();
    }
  }

  Future<RouteOutcome> back({
    Future<bool> Function()? confirmDiscard,
    bool Function()? stillCurrent,
  }) async {
    if (!live || _leaving || _activating) return RouteOutcome.unavailable;
    _cancelRoutes();
    final request = _routeRevision;
    final editor = active;
    final owner = editor.owner;
    final policy = actionRevision;
    bool current() =>
        live &&
        !_leaving &&
        request == _routeRevision &&
        editor == _active &&
        actionRevision == policy &&
        (stillCurrent?.call() ?? true);
    final pending = owner.pendingWrite;
    if (pending != null && !await pending) return RouteOutcome.unavailable;
    if (!current()) return RouteOutcome.superseded;
    if (owner.canGoBack) {
      final source = owner.recentPanels.first;
      final stamp = editor._routeStamp;
      if (!editor._routeBinding(source, 'back')) {
        return RouteOutcome.unavailable;
      }
      if (source == 'form' && owner.hasChanges) {
        final discard = await confirmDiscard?.call() ?? false;
        if (!current() || stamp != editor._routeStamp) {
          return RouteOutcome.superseded;
        }
        if (!discard) return RouteOutcome.canceled;
      }
      if (!editor._routeBinding(source, 'back')) {
        return RouteOutcome.unavailable;
      }
      if (source == 'form') owner.cancelEdit();
      owner.goBack();
    } else {
      if (_history.isEmpty) return RouteOutcome.unavailable;
      if (!_switchDestination(_history.last)) return RouteOutcome.unavailable;
      _history.removeLast();
    }
    _actionRevision++;
    router.notify(handle, this);
    return RouteOutcome.opened;
  }
}

extension on RecordPanels {
  Object get _routeStamp => (
    owner.currentVisit,
    owner.draftRevision,
    owner.pendingWrite,
    owner.selectedRecordId,
    owner.selectedRelatedId,
    owner.selectedRelatedMapId,
    owner.activePanel,
    owner.recentPanels.length,
    owner.snapshot,
    owner.collectionQuery('collection'),
    owner.isLoading,
  );

  bool _routeBinding(String source, String event) {
    final binding = surface.placements[source]?.events[event];
    return binding != null &&
        (session._permission?.call(this, binding) ?? true);
  }

  bool _allowsRoute(RouteIntent intent) {
    if (_disposed || _primary != null) return false;
    if (intent == RouteIntent.collection) return true;
    if (!_routeBinding('collection', 'select')) return false;
    return switch (intent) {
      RouteIntent.edit => form != null && _routeBinding('inspection', 'edit'),
      RouteIntent.related ||
      RouteIntent.child => _routeBinding('inspection', 'open_related'),
      RouteIntent.rules => _routeBinding('inspection', 'open_rules'),
      _ => true,
    };
  }
}
