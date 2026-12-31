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
