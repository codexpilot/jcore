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
/// Inline v7 declarations continue to use the host's local event contract.
final class _ActionReader {
  _ActionReader(_Node root, Iterable<ActionXContract> contracts) {
    final byCode = <String, ActionXContract>{};
    for (final contract in contracts) {
      if (byCode.containsKey(contract.code) ||
          _events.containsKey(contract.event)) {
        throw ArgumentError(
          'Duplicate host ActionX code or event: ${contract.code}',
        );
      }
      byCode[contract.code] = contract;
      _events[contract.event] = contract;
    }
    if (root.has('actionCatalog')) {
      _catalog = root.index('actionCatalog', (node) {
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
      }, id: 'c');
    }
  }

  final _events = <String, ActionXContract>{};
  Map<String, _ActionDefaults> _catalog = const {};

  static ActionXIcon _icon(_Node node) => ActionXIcon.values.byName(
    node.oneOf('icon', ActionXIcon.values.map((v) => v.name)),
  );

  ActionX read(_Node node) {
    final referenced = node.has('ref');
    node.only(
      referenced
          ? {'ref', 'as', 'priority', 'label'}
          : {'actionx', 'label', 'icon', 'group', 'priority'},
    );
    final event = node.text(referenced ? 'as' : 'actionx');
    if (event == 'change' || event == 'select') {
      node.fail('actionx', 'reserved event');
    }
    final contract = _events[event];
    _ActionDefaults? defaults;
    if (referenced) {
      final code = node.text('ref');
      defaults = _catalog[code] ?? node.fail('ref', 'unknown reference $code');
      if (defaults.contract != contract) {
        node.fail(
          'as',
          '$code requires ${defaults.contract.event}, got $event',
        );
      }
    } else if (_events.isNotEmpty && contract == null) {
      node.fail('actionx', 'unknown event $event');
    }
    final priority = ActionXPriority.values.byName(
      node.oneOf('priority', ActionXPriority.values.map((v) => v.name)),
    );
    if ((event == 'back') != (priority == ActionXPriority.pinned)) {
      node.fail('priority', 'only Back must be pinned');
    }
    return ActionX._(
      event,
      defaults != null && !node.has('label')
          ? defaults.label
          : node.text('label'),
      defaults?.icon ?? _icon(node),
      defaults?.group ?? node.text('group'),
      priority,
      contract,
    );
  }
}
