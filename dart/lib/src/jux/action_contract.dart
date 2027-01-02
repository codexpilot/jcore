part of 'panel_workspace.dart';

enum ActionXKind { navigate, data }

/// The host authorizes a meaning, a local event and an explicit operation
/// for each placement role. A definition in the document grants no access.
final class ActionXContract {
  ActionXContract(
    this.code,
    this.event,
    this.kind,
    Map<String, String> operations, {
    Map<String, PanelValueType> inputs = const {},
  }) : operations = Map.unmodifiable(operations),
       inputs = Map.unmodifiable(inputs);

  final String code, event;
  final ActionXKind kind;
  final Map<String, PanelValueType> inputs;
  final Map<String, String> operations;
}

typedef _ActionDefaults = ({
  ActionXContract contract,
  String label,
  ActionXIcon icon,
  String group,
});

/// Read references directly so identity survives both validation and dispatch.
final class _ActionReader {
  _ActionReader(
    _Node root,
    Iterable<ActionXContract> contracts, {
    required bool allowEmpty,
  }) {
    final byCode = <String, ActionXContract>{};
    final events = <String>{};
    for (final contract in contracts) {
      if (byCode.containsKey(contract.code) || !events.add(contract.event)) {
        throw ArgumentError(
          'Duplicate host ActionX code or event: ${contract.code}',
        );
      }
      byCode[contract.code] = contract;
    }
    _catalog = root.index(
      'actionCatalog',
      (node) {
        node.only({'c', 'n', 'icon', 'group', 'kind'});
        final code = node.text('c');
        final contract =
            byCode[code] ?? node.fail('c', 'unknown ActionX $code');
        node.expect('kind', contract.kind.name);
        return (
          contract: contract,
          label: node.text('n'),
          icon: _icon(node),
          group: node.text('group'),
        );
      },
      id: 'c',
      allowEmpty: allowEmpty,
    );
  }

  late final Map<String, _ActionDefaults> _catalog;

  static ActionXIcon _icon(_Node node) => ActionXIcon.values.byName(
    node.oneOf('icon', ActionXIcon.values.map((v) => v.name)),
  );

  ActionX read(_Node node) {
    node.only({'ref', 'as', 'priority', 'label'});
    final event = node.text('as');
    if (event == 'change' || event == 'select') {
      node.fail('as', 'reserved event');
    }
    final code = node.text('ref');
    final defaults =
        _catalog[code] ?? node.fail('ref', 'unknown reference $code');
    final contract = defaults.contract;
    if (contract.event != event) {
      node.fail('as', '$code requires ${contract.event}, got $event');
    }
    final priority = ActionXPriority.values.byName(
      node.oneOf('priority', ActionXPriority.values.map((v) => v.name)),
    );
    if ((event == 'back') != (priority == ActionXPriority.pinned)) {
      node.fail('priority', 'only Back must be pinned');
    }
    return ActionX._(
      event,
      node.has('label') ? node.text('label') : defaults.label,
      defaults.icon,
      defaults.group,
      priority,
      contract,
    );
  }
}

/// Ordered collection menus precede direct actions. Membership uses local
/// action names so a placement cannot rename or regroup catalog entries.
final class PanelActionMenu {
  const PanelActionMenu._(this.key, this.label, this.icon, this.items);

  final String key, label;
  final ActionXIcon icon;
  final List<String> items;

  UxTextReference textReference(String panelKey) =>
      UxTextReference.derived(null, label, [
        ['panel', panelKey, 'menu', key],
      ]);

  static List<PanelActionMenu> _read(
    _Node panel,
    UIX uix,
    Map<String, ActionX> actions,
  ) {
    const property = 'actionMenus';
    if (uix != UIX.collectionPanel) {
      if (panel.has(property)) panel.fail(property, 'collections only');
      return const [];
    }
    const steps = {'first', 'previous', 'next', 'last'};
    final dynamicKeys = actions.keys.toSet()..removeAll({'back', 'refresh'});
    if (dynamicKeys.any(steps.contains) ||
        actions.values.any(
          (a) => steps.any((step) => a.contract.code == 'record.$step'),
        )) {
      panel.fail('actions', 'record navigation is not a collection action');
    }
    if (!panel.has(property)) {
      if (dynamicKeys.length > 3) {
        panel.fail(property, 'more than three dynamic actions require a menu');
      }
      return const [];
    }
    final menus = panel.index(property, (node) {
      node.only({'key', 'label', 'icon', 'items'});
      final items = node.strings('items');
      for (final item in items) {
        if (!dynamicKeys.remove(item)) {
          node.fail('items', 'expected a distinct dynamic action, got $item');
        }
      }
      return PanelActionMenu._(
        node.text('key'),
        node.text('label'),
        _ActionReader._icon(node),
        items,
      );
    });
    if (menus.length > 2) panel.fail(property, 'at most two menus');
    return List.unmodifiable(menus.values);
  }
}
