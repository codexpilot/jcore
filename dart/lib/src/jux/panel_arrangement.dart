part of 'panel_workspace.dart';

const _kinds = {
  'L1': SurfaceLayoutKind.single,
  'L2': SurfaceLayoutKind.dualEqual,
  'L2A': SurfaceLayoutKind.dualMajorMinor,
  'L2B': SurfaceLayoutKind.dualMajorMinor,
  'L3': SurfaceLayoutKind.tripleEqual,
  'L3A': SurfaceLayoutKind.tripleThreeTwoTwo,
  'L3B': SurfaceLayoutKind.tripleTwoThreeTwo,
  'L3C': SurfaceLayoutKind.tripleTwoTwoThree,
  'L3D': SurfaceLayoutKind.tripleThreeTwoStack,
  'L3E': SurfaceLayoutKind.tripleTwoThreeStack,
  'L3F': SurfaceLayoutKind.tripleStackTwoThree,
  'L3G': SurfaceLayoutKind.tripleStackThreeTwo,
  'L3H': SurfaceLayoutKind.tripleTopMajorMinor,
  'L3I': SurfaceLayoutKind.tripleTopMinorMajor,
  'L3J': SurfaceLayoutKind.tripleTopEqual,
  'L4': SurfaceLayoutKind.fourCenterSubpanel,
  'L4A': SurfaceLayoutKind.fourEqualGrid,
};

Map<int, T> _thresholds<T>(_Node node, T Function(String) parse, int first) {
  final rows = <int, T>{};
  for (final key in node.data.keys) {
    final bars = int.tryParse(key);
    if (bars == null || bars < 2 || bars.toString() != key) {
      node.fail(key, 'invalid Bars');
    }
    rows[bars] = parse(key);
  }
  if (!rows.keys.any((k) => k <= first)) {
    node.fail('$first', 'missing initial rule');
  }
  return Map.unmodifiable(rows);
}

int _floor(Map<int, Object> rules, int bars) =>
    rules.keys.where((k) => k <= bars).reduce((a, b) => a > b ? a : b);

/// A null target means return to the caller of this placement.
typedef PanelTransition = ({String? push, List<String> onlyIn});

Map<(String, String), PanelTransition> _transitions(
  _Node node,
  Map<String, PanelPlacementDef> placements,
  Iterable<String> layouts,
) {
  node.only(placements.keys);
  final result = <(String, String), PanelTransition>{};
  for (final source in node.data.keys) {
    final events = node.child(source)..only(placements[source]!.events.keys);
    for (final event in events.data.keys) {
      final rule = events.child(event)..only({'push', 'pop', 'onlyIn'});
      if (rule.has('push') == rule.has('pop')) {
        events.fail(event, 'expected exactly one of push or pop');
      }
      if (rule.has('pop')) rule.expect('pop', true);
      final target = rule.has('push')
          ? rule.oneOf('push', placements.keys)
          : null;
      if (target == source) rule.fail('push', 'cannot push the caller');
      final onlyIn = rule.has('onlyIn')
          ? rule.strings('onlyIn')
          : const <String>[];
      if (!onlyIn.every(layouts.contains)) {
        rule.fail('onlyIn', 'unknown layout');
      }
      result[(source, event)] = (push: target, onlyIn: onlyIn);
    }
  }
  return Map.unmodifiable(result);
}

final class PanelSurface {
  PanelSurface._(
    this.key,
    this.title,
    this.controller,
    this.initialPlacement,
    this.placements,
    this.layoutByBars,
    this.userLayouts,
    this.layouts,
    this.transitions,
  );
  final String key, title, controller, initialPlacement;
  final Map<String, PanelPlacementDef> placements;
  final Map<int, String> layoutByBars;
  final List<String> userLayouts;
  final Map<String, PanelArrangement> layouts;
  final Map<(String, String), PanelTransition> transitions;

  PanelTransition? transition(String source, String event, String layout) {
    final rule = transitions[(source, event)];
    return rule != null && (rule.onlyIn.isEmpty || rule.onlyIn.contains(layout))
        ? rule
        : null;
  }

  int threshold(int bars) => _floor(layoutByBars, bars < 2 ? 2 : bars);
  PanelArrangement resolve(
    int bars,
    bool Function(PanelArrangement) fits, {
    String? preferred,
  }) {
    final code = userLayouts.contains(preferred)
        ? preferred!
        : layoutByBars[threshold(bars)]!;
    for (final key in [code, ...layouts[code]!.fallbacks]) {
      final candidate = layouts[key]!;
      if (key == 'L1' || (bars >= candidate.minimumBars && fits(candidate))) {
        return candidate;
      }
    }
    return layouts['L1']!;
  }

  factory PanelSurface._read(
    _Node node,
    int? workspace,
    Map<String, PanelContent> panels,
    Map<String, PanelControllerContract> controllers,
    Map<String, PanelModelContract> models,
    Map<String, PanelRelationship> relationships,
  ) {
    node.only({
      'key',
      'schemaVersion',
      'uix',
      'title',
      'supportedWorkspaces',
      'viewModelBinding',
      'initialPlacement',
      'refreshPolicy',
      'transitions',
      'placements',
      'layoutByBars',
      'userLayouts',
      'layouts',
    });
    node.expect('schemaVersion', 3);
    node.expect('refreshPolicy', 'reconcileById');
    node.expect('uix', UIX.recordSurface.i);
    final supported = node.get<List>('supportedWorkspaces');
    if (workspace == null
        ? !supported.any(const {1, 2}.contains)
        : !supported.contains(workspace)) {
      node.fail('supportedWorkspaces', 'unsupported Workspace');
    }
    final name = node.text('viewModelBinding');
    final contract =
        controllers[name] ??
        node.fail('viewModelBinding', 'unknown controller');
    final p = node.child('placements');
    final placements = <String, PanelPlacementDef>{
      for (final key in p.data.keys)
        key: PanelPlacementDef._read(
          key,
          p.child(key),
          panels,
          contract,
          models,
          relationships,
        ),
    };
    for (final placement in placements.values) {
      final relation = placement.relationship;
      if (relation == null) continue;
      final source = placement.inputs['parentId'];
      if (placement.inputs['selectedId'] == source ||
          !placements.values.any(
            (parent) =>
                parent.relationship == null &&
                parent.content.definition.dataSchemaRef == relation.parent &&
                parent.inputs['selectedId'] == source,
          )) {
        p
            .child(placement.key)
            .fail('inputs.parentId', 'wrong relationship owner');
      }
    }
    final initial = node.oneOf('initialPlacement', placements.keys);
    final l = node.child('layouts')..only(_kinds.keys);
    if (!l.has('L1')) l.fail('L1', 'required');
    final layouts = <String, PanelArrangement>{
      for (final key in l.data.keys)
        key: PanelArrangement._read(
          key,
          l.child(key),
          placements.keys,
          l.data.keys,
        ),
    };
    final rules = node.child('layoutByBars');
    final defaults = _thresholds(
      rules,
      (key) => rules.oneOf(key, layouts.keys),
      2,
    );
    final choices = node.strings('userLayouts', allowEmpty: true);
    if (!choices.every(layouts.containsKey)) {
      node.fail('userLayouts', 'unknown layout');
    }
    final navigation = node.child('transitions');
    final transitions = _transitions(navigation, placements, layouts.keys);
    for (final placement in placements.values) {
      final close = placement.content.closeAction;
      if (close == null) continue;
      final rule = transitions[(placement.key, close)];
      if (rule == null ||
          rule.push != null ||
          (rule.onlyIn.isNotEmpty &&
              !layouts.keys.every(rule.onlyIn.contains))) {
        navigation.fail(
          '${placement.key}.$close',
          'Close must pop in every layout',
        );
      }
    }
    return PanelSurface._(
      node.text('key'),
      node.text('title'),
      name,
      initial,
      Map.unmodifiable(placements),
      defaults,
      choices,
      Map.unmodifiable(layouts),
      transitions,
    );
  }
}

typedef PanelLimit = ({int minimum, int tolerance, bool locked});

final class PanelArrangement {
  PanelArrangement._(
    this.code,
    this.geometry,
    this.slots,
    this.modesByBars,
    this.switchTogether,
    this.fallbacks,
    this.widths,
    this.heights,
    this.resizeColumns,
    this.resizeStack,
    this.minimumBars,
    this.initialCenterShare,
  );
  final String code;
  final SurfaceLayoutDefinition geometry;
  final Map<String, List<String>> slots;
  final Map<int, Map<String, PanelMode>> modesByBars;
  final List<List<String>> switchTogether;
  final List<String> fallbacks;
  final Map<String, PanelLimit> widths, heights;
  final bool resizeColumns, resizeStack;
  final int minimumBars;
  final double? initialCenterShare;

  int modeThreshold(int bars) => _floor(modesByBars, bars < 2 ? 2 : bars);
  Map<String, PanelMode> modes(int bars) => modesByBars[modeThreshold(bars)]!;

  /// Most recently used placement wins in each slot or linked group.
  Map<String, String> visible(List<String> recent) {
    final out = <String, String>{
      for (final e in slots.entries)
        e.key: recent.where(e.value.contains).firstOrNull ?? e.value.first,
    };
    for (final group in switchTogether) {
      final active = recent
          .where((id) => group.any((s) => slots[s]!.contains(id)))
          .firstOrNull;
      if (active == null) continue;
      final index = slots[group.firstWhere((s) => slots[s]!.contains(active))]!
          .indexOf(active);
      for (final s in group) {
        out[s] = slots[s]![index];
      }
    }
    return out;
  }

  factory PanelArrangement._read(
    String code,
    _Node node,
    Iterable<String> placements,
    Iterable<String> layouts,
  ) {
    node.only({
      'slots',
      'modesByBars',
      'switchTogether',
      'widths',
      'heights',
      'resizeColumns',
      'resizeStack',
      'initialCenterShare',
      'fallbacks',
    });
    final geometry = SurfaceLayoutDefinition.forKind(_kinds[code]!);
    final s = node.child('slots')..only(geometry.slotKeys, exact: true);
    final slots = {for (final key in s.data.keys) key: s.strings(key)};
    final assigned = slots.values.expand((v) => v).toList();
    if (assigned.length != placements.length ||
        !placements.every(assigned.contains)) {
      node.fail('slots', 'expected each placement exactly once');
    }
    final groups = <List<String>>[];
    final paired = <String>{};
    if (node.has('switchTogether')) {
      for (final value in node.get<List>('switchTogether')) {
        final group = _strings(value, '${node.path}.switchTogether');
        if (group.length < 2 ||
            !group.every(
              (key) =>
                  slots.containsKey(key) &&
                  paired.add(key) &&
                  slots[key]!.length == slots[group.first]!.length,
            )) {
          node.fail(
            'switchTogether',
            'expected disjoint slots of equal length',
          );
        }
        groups.add(group);
      }
    }
    Map<String, PanelLimit> limits(
      String key,
      String unit,
      Iterable<String> names,
    ) {
      if (!node.has(key)) return const {};
      final rules = node.child(key)..only(names);
      final result = <String, PanelLimit>{};
      for (final id in rules.data.keys) {
        final r = rules.child(id)
          ..only({'minimum$unit', 'tolerance$unit', 'locked'});
        final min = r.get<int>('minimum$unit');
        final tolerance = r.has('tolerance$unit')
            ? r.get<int>('tolerance$unit')
            : 0;
        final locked = r.has('locked') && r.get<bool>('locked');
        if (tolerance < 0 || tolerance >= min || (locked && tolerance != 0)) {
          rules.fail(id, 'invalid minimum or tolerance');
        }
        result[id] = (minimum: min, tolerance: tolerance, locked: locked);
      }
      return Map.unmodifiable(result);
    }

    final widths = limits('widths', 'Bars', geometry.columns.map((c) => c.key));
    final sharedWidth = geometry.sharedColumnWidth;
    if (sharedWidth && widths.length > 1) {
      node.fail('widths', 'equal columns require one shared width');
    }
    final heights = limits('heights', 'Dp', [
      ?geometry.topSlot?.key,
      for (final c in geometry.columns)
        if (geometry.fixedEqualRows && c.slots.length > 1)
          'equalRows'
        else
          ...c.slots.map((s) => s.key),
    ]);
    var minimumBars = 0;
    for (final c in geometry.columns) {
      final w = sharedWidth ? widths.values.firstOrNull : widths[c.key];
      final min = w == null ? c.minCol : w.minimum - w.tolerance;
      minimumBars += min < c.minCol ? c.minCol : min;
    }
    final m = node.child('modesByBars');
    final modes = _thresholds<Map<String, PanelMode>>(m, (key) {
      final row = m.child(key)..only(placements, exact: true);
      return Map.unmodifiable({
        for (final p in placements)
          p: row.oneOf(p, {'default', 'special'}) == 'special'
              ? PanelMode.special
              : PanelMode.defaultMode,
      });
    }, minimumBars);
    final fallbacks = node.strings('fallbacks', allowEmpty: true);
    if (fallbacks.contains(code) || !fallbacks.every(layouts.contains)) {
      node.fail('fallbacks', 'invalid layout');
    }
    final share = node.has('initialCenterShare')
        ? node.get<num>('initialCenterShare').toDouble()
        : null;
    if (share != null && (code != 'L4' || !(share > 0 && share < 1))) {
      node.fail('initialCenterShare', 'expected L4 share between zero and one');
    }
    return PanelArrangement._(
      code,
      geometry,
      Map.unmodifiable(slots),
      modes,
      List.unmodifiable(groups),
      fallbacks,
      widths,
      heights,
      !node.has('resizeColumns') || node.get<bool>('resizeColumns'),
      !node.has('resizeStack') || node.get<bool>('resizeStack'),
      minimumBars,
      share,
    );
  }
}
