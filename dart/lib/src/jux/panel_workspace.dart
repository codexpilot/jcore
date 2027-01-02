/// Versioned Panel Workspace reader. The signed-in v1 Surface loader stays
/// strict. A host must supply its authorized models and controller contracts.
library;

import '../model/metadata.dart';
import '../data/db_context.dart' show RelationshipPolicy;
import '../registry/datatype_registry.dart';
import 'ux_identity.dart';
import 'catalog.dart';
import 'collection_view.dart';
import 'dimension_set.dart';
import 'mapx_owner_matcher.dart';
import 'surface_layout.dart';
import 'uxdef.dart';

part 'action_contract.dart';
part 'panel_binding.dart';
part 'browser_body.dart';
part 'panel_placement.dart';
part 'panel_arrangement.dart';
part 'route_x.dart';

typedef _Json = Map<String, dynamic>;
typedef PanelCatalog = ({int group, String idField, String labelField});

enum PanelMode { defaultMode, special }

final class PanelWorkspace {
  PanelWorkspace._(this.workspace, this.panels, this.surfaces, this.routes);
  final RouteXCatalog routes;
  final WorkspaceDef workspace;
  final Map<String, PanelContent> panels;
  final Map<String, PanelSurface> surfaces;

  factory PanelWorkspace.fromJson(
    Map<String, dynamic> json, {
    required Map<String, PanelModelContract> models,
    required Map<String, PanelControllerContract> controllers,
    required Set<PanelCatalog> catalogs,
    Map<String, PanelRelationship> relationships = const {},
    required Iterable<ActionXContract> actionContracts,
  }) {
    final root = _Node(json, 'workspace')
      ..only({
        'workspace',
        'navigation',
        'dimensionSets',
        'surfaces',
        'panels',
        'actionCatalog',
        'routes',
      });
    final header = root.child('workspace');
    if (header.has('primaryDestinations')) {
      header.strings('primaryDestinations');
    }
    final workspace = WorkspaceDef.fromJson(header.data);
    final errors = workspace.validate();
    if (errors.isNotEmpty) throw FormatException(errors.join(', '));
    final nav = root.child('navigation');
    nav.expect('rail', UIX.navigationRail.i);
    nav.expect('bottom', UIX.bottomNavigationBar.i);
    nav.expect('drawer', UIX.navigationDrawer.i);
    nav.oneOf('defaultPlacement', {'left', 'right', 'bottom'});
    final (panels, surfaces) = _components(
      root,
      models,
      controllers,
      catalogs,
      relationships,
      actionContracts,
      workspace.uix.i,
    );
    for (final d in workspace.destinations) {
      if (!surfaces.containsKey(d.viewKey)) {
        header.fail(
          'destinations.${d.id}.viewKey',
          'unknown Surface ${d.viewKey}',
        );
      }
    }
    final routes = RouteXCatalog.fromJson(
      root.has('routes') ? root.get<List>('routes') : const [],
    );
    final document = PanelWorkspace._(workspace, panels, surfaces, routes);
    routes.validateFor(document, models);
    return document;
  }

  /// Validate a partial catalog while its owner is still composing workspaces.
  /// The complete reader always requires the workspace and its reachable graph.
  static Iterable<PanelSurface> validateComponents({
    required List<Map<String, dynamic>> panels,
    required List<Map<String, dynamic>> actions,
    required List<Map<String, dynamic>> surfaces,
    required Map<String, dynamic> dimensions,
    required Map<String, PanelModelContract> models,
    required Map<String, PanelControllerContract> controllers,
    required Set<PanelCatalog> catalogs,
    required Map<String, PanelRelationship> relationships,
    required Iterable<ActionXContract> actionContracts,
  }) => _components(
    _Node({
      'panels': panels,
      'actionCatalog': actions,
      'surfaces': surfaces,
      'dimensionSets': dimensions,
    }, 'catalog'),
    models,
    controllers,
    catalogs,
    relationships,
    actionContracts,
    null,
  ).$2.values;

  static (Map<String, PanelContent>, Map<String, PanelSurface>) _components(
    _Node root,
    Map<String, PanelModelContract> models,
    Map<String, PanelControllerContract> controllers,
    Set<PanelCatalog> catalogs,
    Map<String, PanelRelationship> relationships,
    Iterable<ActionXContract> actionContracts,
    int? workspaceType,
  ) {
    final standalone = workspaceType == null;
    final definitions = root.index('panels', (node) {
      final version = node.get<int>('schemaVersion');
      if (version != 8) {
        node.fail(
          'schemaVersion',
          'Unsupported Panel schemaVersion $version. Expected 8 with ActionX references.',
        );
      }
      return node;
    }, allowEmpty: standalone);
    final actions = _ActionReader(
      root,
      actionContracts,
      allowEmpty: standalone,
    );
    final dimensions = <String, DimensionSet>{};
    if (root.has('dimensionSets')) {
      final sets = root.child('dimensionSets');
      for (final key in sets.data.keys) {
        if (key.trim().isEmpty) sets.fail(key, 'empty name');
        final set = sets.child(key);
        final definition = DimensionSet.fromJson(set.data, set.path);
        if (!catalogs.any((c) => c.group == definition.typexGroup)) {
          set.fail('typexGroup', 'unauthorized catalog');
        }
        dimensions[key] = definition;
      }
    }
    final panels = Map<String, PanelContent>.unmodifiable({
      for (final e in definitions.entries)
        e.key: PanelContent._read(
          e.value,
          models,
          catalogs,
          dimensions,
          actions,
        ),
    });
    final surfaces = root.index(
      'surfaces',
      (s) => PanelSurface._read(
        s,
        workspaceType,
        panels,
        controllers,
        models,
        relationships,
      ),
      allowEmpty: standalone,
    );
    return (panels, surfaces);
  }
}

/// A Body can only project fields already authorized on the definition.
final class PanelBody {
  PanelBody._(
    this.panel,
    this.verticalScroll,
    this.labels,
    this.columns,
    this.browser,
  );
  final BrowserBody? browser;
  final PanelDef panel;
  final bool verticalScroll;
  final String? labels;
  final int? columns;
}

enum ActionXPriority { pinned, primary, secondary }

enum ActionXIcon { refresh, related, rules, add, back, edit, save, close, more }

final class ActionX {
  ActionX._(
    this.key,
    this.label,
    this.icon,
    this.group,
    this.priority,
    this.contract,
  );
  final ActionXContract contract;
  final String key, label;
  final ActionXIcon icon;
  final String group;
  final ActionXPriority priority;

  /// Use the ActionX name for new translations and reuse existing catalogs.
  UxTextReference textReference({required String panelKey}) =>
      UxTextReference.derived(null, label, [
        ['panel', panelKey, 'actionx', key],
        ['actionx', key],
        ['panel', panelKey, 'command', key],
        ['command', key],
      ]);
}

final class PanelContent {
  PanelContent._(
    this.definition,
    this.showAlert,
    this.closeAction,
    this.actions,
    this.actionMenus,
    this.readQueryId,
    this.writeQueryId,
    this.choices,
    this.editors,
    this.standard,
    this.special,
  );
  final PanelDef definition;
  final bool showAlert;
  final String? closeAction;
  final List<ActionX> actions;
  final List<PanelActionMenu> actionMenus;
  final int readQueryId;
  final int? writeQueryId;
  final Map<String, PanelCatalog> choices;
  final Map<String, PanelEditor> editors;
  final PanelBody standard;
  final PanelBody? special;

  PanelBody body(PanelMode mode) =>
      mode == PanelMode.special ? special ?? standard : standard;

  factory PanelContent._read(
    _Node node,
    Map<String, PanelModelContract> models,
    Set<PanelCatalog> catalogs,
    Map<String, DimensionSet> dimensions,
    _ActionReader actionReader,
  ) {
    node.only({
      'key',
      'schemaVersion',
      'uix',
      'title',
      'topBar',
      'actionBar',
      'actionMenus',
      'dataSchemaRef',
      'readQueryId',
      'writeQueryId',
      'fields',
      'actions',
      'body',
      'auxiliarySources',
    });
    final uix = UIX.byId(node.get<int>('uix'));
    if (uix == null || uix.placement != 'panel') {
      node.fail('uix', 'unknown Panel');
    }
    final schema = node.text('dataSchemaRef');
    final model =
        models[schema] ??
        node.fail('dataSchemaRef', 'unauthorized model $schema');
    if (model.owner.c != schema) node.fail('dataSchemaRef', 'wrong owner');
    node.expect('readQueryId', model.read);
    final form = uix == UIX.formPanel;
    if (form && model.write == null) {
      node.fail('writeQueryId', 'read-only model');
    }
    if (form || node.has('writeQueryId')) {
      if (!form) node.fail('writeQueryId', 'only Forms can write');
      node.expect('writeQueryId', model.write!);
    }
    final sources = node.has('auxiliarySources')
        ? node.index('auxiliarySources', (src) {
            src.only({
              'key',
              'kind',
              'typexGroup',
              'targetIdField',
              'targetLabelField',
            });
            src.expect('kind', 'typex');
            final catalog = (
              group: src.get<int>('typexGroup'),
              idField: src.text('targetIdField'),
              labelField: src.text('targetLabelField'),
            );
            if (!catalogs.contains(catalog)) {
              src.fail('typexGroup', 'unauthorized catalog');
            }
            return catalog;
          })
        : const <String, PanelCatalog>{};
    final choices = <String, PanelCatalog>{};
    final editors = <String, PanelEditor>{};
    final fields = node.index('fields', (f) {
      f.only({
        'key',
        'label',
        'control',
        'source',
        'readOnly',
        'rules',
        'dimensionSet',
        'dimensionStyle',
      });
      final key = f.text('key');
      final field = model.fields[key] ?? f.fail('key', 'unknown field');
      final requested = f.text('control');
      final readOnly = f.get<bool>('readOnly');
      final grant = model.editors[key];
      if (f.has('source')) {
        final source = sources[f.text('source')];
        if (source == null || source != grant?.catalog) {
          f.fail('source', 'unauthorized source');
        }
        choices[key] = source;
      }
      if (readOnly) {
        if (requested != 'display') f.fail('control', 'expected display');
        if (f.has('rules')) f.fail('rules', 'only editable Form fields');
        if (f.has('source') && uix != UIX.inspectionPanel) {
          f.fail('source', 'expected an Inspection label');
        }
        if (f.has('dimensionSet') || f.has('dimensionStyle')) {
          f.fail('dimensionSet', 'expected a dimensional selector');
        }
        return FieldBinding.fromJson(f.data, f.path);
      }
      if (!form || grant == null) {
        f.fail('control', 'unsupported access to $key');
      }
      final String control;
      try {
        control = grant.resolve(requested, field.dt!);
      } on FormatException catch (e) {
        f.fail('control', e.message);
      }
      if (grant.catalog != null && !f.has('source')) {
        f.fail('source', 'missing catalog source');
      }
      if (control == 'dimensional_typex_selector') {
        final set = dimensions[f.text('dimensionSet')];
        if (set == null || set.typexGroup != grant.catalog?.group) {
          f.fail('dimensionSet', 'unknown set or incompatible catalog');
        }
      } else if (f.has('dimensionSet') || f.has('dimensionStyle')) {
        f.fail('dimensionSet', 'expected a dimensional selector');
      }
      final rules = <PanelRule>{};
      if (f.has('rules')) {
        for (final code in f.strings('rules', allowEmpty: true)) {
          final rule = PanelRule.values.asNameMap()[code];
          if (rule == null ||
              rule == PanelRule.nonBlank &&
                  !DataTypeRegistry.isValidText(field.dt!)) {
            f.fail('rules', 'unknown or incompatible rule $code');
          }
          rules.add(rule);
        }
      }
      editors[key] = PanelEditor._(control, grant, rules);
      return FieldBinding.fromJson(
        {...f.data, 'control': control},
        f.path,
        dimensionSets: dimensions,
      );
    });
    final actions = node.index(
      'actions',
      actionReader.read,
      id: 'as',
      allowEmpty: true,
    );
    if (actions.values
            .where((c) => c.priority == ActionXPriority.primary)
            .length >
        1) {
      node.fail('actions', 'expected at most one primary ActionX');
    }
    final actionBar = node.has('actionBar')
        ? PanelActionBarConfig.fromJson(
            node.data['actionBar'],
            '${node.path}.actionBar',
          )
        : const PanelActionBarConfig();
    final topBar = node.child('topBar')..only({'showAlert', 'closeAction'});
    final close = topBar.has('closeAction') ? topBar.text('closeAction') : null;
    if (close != null &&
        (!form || close != 'cancel' || !actions.containsKey(close))) {
      topBar.fail('closeAction', 'expected the local Form cancel ActionX');
    }
    PanelDef project(Iterable<FieldBinding> visible, [CollectionView? view]) =>
        PanelDef(
          key: node.text('key'),
          schemaVersion: node.get<int>('schemaVersion'),
          uix: uix,
          title: node.text('title'),
          dataSchemaRef: schema,
          fields: List.unmodifiable(visible),
          // ActionX belongs to the shared Panel shell, outside both Bodies.
          commands: const [],
          actionBar: actionBar,
          collectionView: view,
        );
    final body = node.child('body')..only({'default', 'special'});
    PanelBody parse(String name) {
      final b = body.child(name);
      final keys = b.strings('fields');
      final visible = [
        for (final key in keys)
          fields[key] ?? b.fail('fields', 'unknown field $key'),
      ];
      BrowserBody? browser;
      CollectionView? view;
      String? labels;
      int? columns;
      if (uix == UIX.collectionPanel) {
        b.only({'fields', 'collectionView', 'verticalScroll'});
        final config = b.child('collectionView')
          ..only({
            'modes',
            'defaultMode',
            'titleField',
            'supportingFields',
            'tableHorizontalScroll',
          });
        view = CollectionView.fromJson(config.data, config.path);
        final errors = view.validate(config.path, keys);
        if (errors.isNotEmpty) throw FormatException(errors.join(', '));
      } else if (uix.browsesRows) {
        browser = BrowserBody._read(b, uix, keys, model);
      } else if (form) {
        b.only({'fields', 'columns', 'verticalScroll'});
        columns = b.get<int>('columns');
        if (columns < 1) b.fail('columns', 'expected positive count');
      } else {
        b.only({'fields', 'labels', 'verticalScroll'});
        labels = b.oneOf('labels', {'above', 'inline'});
      }
      return PanelBody._(
        project(visible, view),
        b.get<bool>('verticalScroll'),
        labels,
        columns,
        browser,
      );
    }

    return PanelContent._(
      project(fields.values),
      topBar.get<bool>('showAlert'),
      close,
      List.unmodifiable(actions.values),
      PanelActionMenu._read(node, uix, actions),
      model.read,
      form ? model.write : null,
      Map.unmodifiable(choices),
      Map.unmodifiable(editors),
      parse('default'),
      body.has('special') ? parse('special') : null,
    );
  }
}

/// Keep the failing path through named placements and nested Body properties.
class _Node {
  _Node(this.data, this.path);
  final _Json data;
  final String path;
  Never fail(String key, String reason) =>
      throw FormatException('$path.$key: $reason');
  bool has(String key) => data.containsKey(key);
  T get<T>(String key) =>
      data[key] is T ? data[key] as T : fail(key, 'expected $T');
  String text(String key) => get<String>(key).trim().isEmpty
      ? fail(key, 'empty name')
      : get<String>(key);
  void expect(String key, Object value) {
    if (data[key] != value) fail(key, 'expected $value');
  }

  String oneOf(String key, Iterable<String> values) {
    final v = text(key);
    return values.contains(v) ? v : fail(key, 'unsupported $v');
  }

  _Node child(String key) => _Node(get<_Json>(key), '$path.$key');
  void only(Iterable<String> keys, {bool exact = false}) {
    for (final k in data.keys) {
      if (k.trim().isEmpty || !keys.contains(k)) fail(k, 'unexpected property');
    }
    if (exact) {
      for (final k in keys) {
        if (!has(k)) fail(k, 'missing property');
      }
    }
  }

  List<String> strings(String key, {bool allowEmpty = false}) =>
      _strings(get<List>(key), '$path.$key', allowEmpty: allowEmpty);
  Map<String, T> index<T>(
    String key,
    T Function(_Node) parse, {
    String id = 'key',
    bool allowEmpty = false,
  }) {
    final out = <String, T>{};
    for (final (i, v) in get<List>(key).indexed) {
      if (v is! _Json) fail('$key[$i]', 'expected object');
      final name = _Node(v, '$path.$key[$i]').text(id);
      if (out.containsKey(name)) fail('$key.$name', 'duplicate');
      out[name] = parse(_Node(v, '$path.$key.$name'));
    }
    if (!allowEmpty && out.isEmpty) fail(key, 'empty');
    return Map.unmodifiable(out);
  }
}

List<String> _strings(Object? value, String path, {bool allowEmpty = false}) {
  if (value is! List ||
      (!allowEmpty && value.isEmpty) ||
      value.any((v) => v is! String || v.trim().isEmpty) ||
      value.toSet().length != value.length) {
    throw FormatException('$path: expected distinct names');
  }
  return List<String>.unmodifiable(value);
}
