part of 'panel_workspace.dart';

/// Supplied by the host independently of the untrusted Workspace.
enum PanelValueType {
  id,
  draft,
  flag,
  field,
  value;

  bool accepts(Object? input) => switch (this) {
    id =>
      input is int ||
          input is BigInt ||
          input is String && input.trim().isNotEmpty,
    field => input is String && input.trim().isNotEmpty,
    // The authorized editor applies the field's control and data type next.
    value =>
      input == null ||
          input is String ||
          input is BigInt ||
          input is num ||
          input is bool,
    flag => input is bool,
    draft => input is Map<String, dynamic>,
  };
}

typedef PanelActionContract = ({
  String event,
  Map<String, PanelValueType> arguments,
  Map<String, Set<Object>> literals,
});
typedef PanelControllerContract = ({
  Map<String, PanelValueType> states,
  Map<String, PanelActionContract> actions,
});

/// Only the validated binding can construct an invocation.
final class PanelAction {
  PanelAction._(this.binding, this.arguments);
  final PanelEventBinding binding;
  final Map<String, Object?> arguments;
  String get source => binding.source;
  String get event => binding.event;
  String get name => binding.action;
}

final class PanelEventBinding {
  PanelEventBinding._(
    this.source,
    this.event,
    this.action,
    this.properties,
    this.constants,
    this.definition,
    this._types,
  );
  final String source, event, action;
  final Map<String, String> properties;
  final Map<String, Object> constants;
  final ActionX? definition;
  final Map<String, PanelValueType> _types;

  PanelAction resolve(Map<String, Object?> payload) =>
      tryResolve(payload) ??
      (throw ArgumentError('Invalid event payload for $source.$event'));

  PanelAction? tryResolve(Map<String, Object?> payload) {
    if ((definition?.contract != null || properties.isNotEmpty) &&
        payload.length != properties.length) {
      return null;
    }
    final args = <String, Object?>{...constants};
    for (final e in properties.entries) {
      final value = payload[e.value];
      if (!payload.containsKey(e.value) || !_types[e.key]!.accepts(value)) {
        return null;
      }
      args[e.key] = value;
    }
    return PanelAction._(this, Map.unmodifiable(args));
  }
}

final class PanelPlacementDef {
  PanelPlacementDef._(
    this.key,
    this.content,
    this.label,
    this.inputs,
    this.events,
    this.allowModeChange,
    this.actionBar,
    this.relationshipKey,
    this.relationship,
  );
  final String key, label;
  final bool allowModeChange;
  final PanelActionBarConfig actionBar;
  final String? relationshipKey;
  final PanelRelationship? relationship;
  bool get canChangeMode => allowModeChange && content.special != null;

  /// A user may select views supplied by either authorized Collection body.
  late final Set<int> collectionViews =
      allowModeChange && content.definition.uix == UIX.collectionPanel
      ? Set.unmodifiable({
          ...content.standard.panel.collectionView!.modes,
          ...?content.special?.panel.collectionView?.modes,
        })
      : const {};
  final PanelContent content;
  final Map<String, String> inputs;
  final Map<String, PanelEventBinding> events;

  Map<String, Object?> project(Map<String, Object?> states) => Map.unmodifiable(
    {for (final e in inputs.entries) e.key: states[e.value]},
  );

  factory PanelPlacementDef._read(
    String key,
    _Node node,
    Map<String, PanelContent> panels,
    PanelControllerContract contract,
    Map<String, PanelModelContract> models,
    Map<String, PanelRelationship> relationships,
  ) {
    node.only({
      'panel',
      'label',
      'inputs',
      'on',
      'allowModeChange',
      'actionBar',
      'relationship',
    });
    final content =
        panels[node.text('panel')] ?? node.fail('panel', 'unknown definition');
    final panel = content.definition;
    final collection = panel.uix == UIX.collectionPanel;
    final form = panel.uix == UIX.formPanel;
    final name = node.has('relationship') ? node.text('relationship') : null;
    final relation = relationships[name];
    final target = models[panel.dataSchemaRef]!;
    if (name != null) {
      if (!collection ||
          relation == null ||
          relation.target != panel.dataSchemaRef ||
          !models.containsKey(relation.parent)) {
        node.fail('relationship', 'unavailable relationship');
      }
      if (relation.field case final field?) {
        final id = models[relation.parent]!.fields['i']!;
        if (target.fields[field]?.dt != id.dt) {
          node.fail('relationship', 'invalid parent field or type');
        }
      }
    } else if (!target.allowStandalone) {
      node.fail('relationship', 'standalone access denied');
    }
    final requiredInputs = <String, PanelValueType>{
      if (collection)
        'selectedId': PanelValueType.id
      else
        'recordId': PanelValueType.id,
      if (relation != null) 'parentId': PanelValueType.id,
      if (form) ...{
        'draft': PanelValueType.draft,
        'saving': PanelValueType.flag,
      },
    };
    final inputs = node.child('inputs')..only(requiredInputs.keys, exact: true);
    for (final e in requiredInputs.entries) {
      final name = inputs.text(e.key);
      if (contract.states[name] != e.value) {
        inputs.fail(e.key, 'incompatible state $name');
      }
    }
    final declared = {for (final action in content.actions) action.key: action};
    final local = <String, Map<String, PanelValueType>>{
      if (collection) 'select': {'id': PanelValueType.id},
      if (form)
        'change': {
          'field': PanelValueType.field,
          'value': PanelValueType.value,
        },
      for (final action in content.actions)
        action.key: action.contract?.inputs ?? const {},
    };
    final on = node.child('on')..only(local.keys);
    final events = <String, PanelEventBinding>{};
    for (final event in on.data.keys) {
      final binding = on.child(event)..only({'action', 'args'});
      final name = binding.text('action');
      final definition = declared[event];
      final rule = definition?.contract;
      if (rule != null && rule.operations[key] != name) {
        binding.fail(
          'action',
          '${panel.key}: ${rule.code} cannot bind $name on $key',
        );
      }
      final action = contract.actions[name];
      if (action == null || action.event != event) {
        binding.fail('action', 'unauthorized $name for $event');
      }
      final args = binding.has('args')
          ? binding.child('args')
          : _Node({}, '${binding.path}.args');
      args.only([
        ...action.arguments.keys,
        ...action.literals.keys,
      ], exact: true);
      final properties = <String, String>{};
      final constants = <String, Object>{};
      for (final entry in action.arguments.entries) {
        final arg = args.child(entry.key)..only({'event'}, exact: true);
        final property = arg.text('event');
        if (local[event]![property] != entry.value) {
          arg.fail('event', 'incompatible $property');
        }
        properties[entry.key] = property;
      }
      for (final entry in action.literals.entries) {
        final arg = args.child(entry.key)..only({'literal'}, exact: true);
        final value = arg.get<Object>('literal');
        if (!entry.value.contains(value)) {
          arg.fail('literal', 'unexpected $value');
        }
        constants[entry.key] = value;
      }
      events[event] = PanelEventBinding._(
        key,
        event,
        name,
        Map.unmodifiable(properties),
        Map.unmodifiable(constants),
        definition,
        Map.unmodifiable(action.arguments),
      );
    }
    final allowModeChange =
        node.has('allowModeChange') && node.get<bool>('allowModeChange');
    if (content.closeAction case final close?) {
      if (events[close]?.action != 'cancel') {
        on.fail(close, 'Close requires an authorized cancel binding');
      }
    }
    return PanelPlacementDef._(
      key,
      content,
      node.has('label') ? node.text('label') : panel.title,
      Map.unmodifiable(inputs.data.cast<String, String>()),
      Map.unmodifiable(events),
      allowModeChange,
      node.has('actionBar')
          ? PanelActionBarConfig.fromJson(
              node.data['actionBar'],
              '${node.path}.actionBar',
            )
          : panel.actionBar,
      name,
      relation,
    );
  }
}
