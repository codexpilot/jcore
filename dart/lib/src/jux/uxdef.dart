/// UX definition parsing and validation for JUX.
///
/// A UX definition is a versioned JSON definition that references a UIX type and
/// declares its placement, supported workspaces, view-model binding, and fields.
library;

import 'bar.dart';
import 'catalog.dart';
import 'collection_view.dart';
import 'dimension_set.dart';
import 'ux_identity.dart';
import 'workspace_bar.dart';

/// Base interface for all UI definitions.
abstract class IUxDef {
  const IUxDef({
    required this.key,
    required this.schemaVersion,
    required this.uix,
  });

  /// Stable definition key (e.g., 'storage_profiles').
  final String key;

  /// JSON format version.
  final int schemaVersion;

  /// Referenced UIX type.
  final UIX uix;

  /// Optional sizing and placement within the parent.
  IBar? get bar;

  /// Validate this definition.
  ///
  /// If [registry] is provided, validates cross-references to other definitions.
  List<String> validate([Map<String, IUxDef>? registry]);
}

/// Workspace definition with navigation and initial destination.
final class WorkspaceDef extends IUxDef {
  const WorkspaceDef({
    required super.key,
    required super.schemaVersion,
    required super.uix,
    this._bar,
    required this.title,
    required this.destinations,
    required this.initialDestination,
    this.primaryDestinations,
    this.textKey,
  });

  static final _defaultBar = WorkspaceBar();
  final WorkspaceBar? _bar;

  @override
  WorkspaceBar get bar => _bar ?? _defaultBar;

  final String title;
  final List<DestinationDef> destinations;
  final String initialDestination;

  /// Optional list of primary destination IDs for bottom navigation.
  /// If provided, these will be shown in the bottom bar (mobile) or
  /// emphasized in navigation (desktop). If null, all destinations
  /// are treated equally.
  final List<String>? primaryDestinations;

  /// Optional text key override for localization lookup.
  ///
  /// When null, derives `workspace.<key>` as the message base.
  final String? textKey;

  @override
  List<String> validate([Map<String, IUxDef>? registry]) {
    final errors = <String>[];
    if (uix.placement != 'workspace') {
      errors.add('$key: UIX ${uix.code} is not a workspace type');
    }
    if (destinations.isEmpty) {
      errors.add('$key: At least one destination is required');
    }
    final destIds = destinations.map((d) => d.id).toSet();
    if (destIds.length != destinations.length) {
      errors.add('$key: Duplicate destination IDs');
    }
    if (!destIds.contains(initialDestination)) {
      errors.add('$key: Initial destination "$initialDestination" not found');
    }

    // Validate primary destinations if specified
    if (primaryDestinations != null) {
      for (final primaryId in primaryDestinations!) {
        if (!destIds.contains(primaryId)) {
          errors.add(
            '$key.primaryDestinations: "$primaryId" not found in destinations',
          );
        }
      }
    }

    // Validate that all viewKeys reference actual surfaces in the registry
    if (registry != null) {
      for (final dest in destinations) {
        final view = registry[dest.viewKey];
        if (view == null) {
          errors.add(
            '$key.destinations["${dest.id}"]: viewKey "${dest.viewKey}" not found in registry',
          );
        } else if (view is! SurfaceDef) {
          errors.add(
            '$key.destinations["${dest.id}"]: viewKey "${dest.viewKey}" must reference a surface, found ${view.runtimeType}',
          );
        } else {
          // Check if this workspace type is supported by the surface
          final surface = view;
          if (!surface.supportedWorkspaces.contains(uix.i)) {
            errors.add(
              '$key.destinations["${dest.id}"]: view "${dest.viewKey}" does not support workspace type ${uix.code} (UIX ${uix.i})',
            );
          }
        }
      }
    }
    return errors;
  }

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives `workspace.<key>`.
  /// Fallback is [title].
  UxTextReference textReference() {
    return UxTextReference.derived(textKey, title, [
      ['workspace', key],
    ]);
  }

  /// Reused surface definitions need a logical occurrence independent of slots.
  UxTargetPath surfacePath(String appKey, DestinationDef destination) =>
      UxTargetPath.build([
        appKey,
        key,
        destination.viewKey,
        if (destinations.where((d) => d.viewKey == destination.viewKey).length >
            1) ...[
          'destination',
          destination.id,
        ],
      ]);

  factory WorkspaceDef.fromJson(Map<String, dynamic> json) {
    final key = _requireString(json, 'key');
    final schemaVersion = _requireInt(json, 'schemaVersion');
    if (schemaVersion != 1) {
      throw FormatException('$key: Only schemaVersion 1 is supported');
    }
    final uixId = _requireInt(json, 'uix');
    final uix = UIX.byId(uixId);
    if (uix == null) {
      throw FormatException('$key: Unknown UIX ID $uixId');
    }
    final title = _requireString(json, 'title');
    final destList = _requireList(json, 'destinations');
    final destinations = <DestinationDef>[];
    for (final item in destList) {
      if (item is! Map<String, dynamic>) {
        throw FormatException('$key.destinations: Expected object');
      }
      destinations.add(DestinationDef.fromJson(item, key));
    }
    final initialDestination = _requireString(json, 'initialDestination');
    final primaryList = json['primaryDestinations'];
    final primaryDestinations = primaryList == null
        ? null
        : (primaryList as List).map((e) => e as String).toList();
    final textKey = readTextKey(json, key);
    return WorkspaceDef(
      key: key,
      schemaVersion: schemaVersion,
      uix: uix,
      bar: _readBar(json, key, WorkspaceBar.fromJson),
      title: title,
      destinations: destinations,
      initialDestination: initialDestination,
      primaryDestinations: primaryDestinations,
      textKey: textKey,
    );
  }
}

/// Navigation destination referencing a surface.
final class DestinationDef {
  const DestinationDef({
    required this.id,
    required this.label,
    required this.viewKey,
    this.textKey,
  });

  final String id;
  final String label;
  final String viewKey;

  /// Optional text key override for localization lookup.
  final String? textKey;

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives
  /// `workspace.<workspaceKey>.destination.<id>`.
  /// Fallback is [label].
  UxTextReference textReference(String workspaceKey) {
    return UxTextReference.derived(textKey, label, [
      ['workspace', workspaceKey, 'destination', id],
    ]);
  }

  factory DestinationDef.fromJson(Map<String, dynamic> json, String parent) {
    final id = _requireString(json, 'id', parent);
    final textKey = readTextKey(json, '$parent.destination.$id');
    return DestinationDef(
      id: id,
      label: _requireString(json, 'label', parent),
      viewKey: _requireString(json, 'viewKey', parent),
      textKey: textKey,
    );
  }
}

/// Surface definition (full view) with optional panel composition.
final class SurfaceDef extends IUxDef {
  const SurfaceDef({
    required super.key,
    required super.schemaVersion,
    required super.uix,
    this.bar,
    required this.title,
    required this.supportedWorkspaces,
    required this.viewModelBinding,
    this.panels,
    this.textKey,
  });

  final String title;
  @override
  final IBar? bar;
  final List<int> supportedWorkspaces;
  final String viewModelBinding;
  final PanelComposition? panels;

  /// Optional text key override for localization lookup.
  final String? textKey;

  @override
  List<String> validate([Map<String, IUxDef>? registry]) {
    final errors = <String>[];
    if (uix.placement != 'surface') {
      errors.add('$key: UIX ${uix.code} is not a surface type');
    }
    if (supportedWorkspaces.isEmpty) {
      errors.add('$key: At least one supported workspace is required');
    }
    for (final wsId in supportedWorkspaces) {
      final ws = UIX.byId(wsId);
      if (ws == null || ws.placement != 'workspace') {
        errors.add('$key.supportedWorkspaces: Invalid workspace UIX ID $wsId');
      }
    }

    // Validate panel references if registry is provided
    if (registry != null && panels != null) {
      final panelKeys = <String>[
        if (panels!.desktop.left != null) panels!.desktop.left!,
        if (panels!.desktop.center != null) panels!.desktop.center!,
        if (panels!.desktop.right != null) panels!.desktop.right!,
        panels!.mobile.startingPanel,
        ...panels!.mobile.transitions.values,
      ];

      for (final panelKey in panelKeys.toSet()) {
        final panel = registry[panelKey];
        if (panel == null) {
          errors.add(
            '$key.panels: Panel reference "$panelKey" not found in registry',
          );
        } else if (panel is! PanelDef) {
          errors.add(
            '$key.panels: "$panelKey" must reference a panel, found ${panel.runtimeType}',
          );
        }
      }
    }
    return errors;
  }

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives `surface.<key>`.
  /// Fallback is [title].
  UxTextReference textReference() {
    return UxTextReference.derived(textKey, title, [
      ['surface', key],
    ]);
  }

  factory SurfaceDef.fromJson(Map<String, dynamic> json) {
    final key = _requireString(json, 'key');
    final schemaVersion = _requireInt(json, 'schemaVersion');
    if (schemaVersion != 1) {
      throw FormatException('$key: Only schemaVersion 1 is supported');
    }
    final uixId = _requireInt(json, 'uix');
    final uix = UIX.byId(uixId);
    if (uix == null) {
      throw FormatException('$key: Unknown UIX ID $uixId');
    }
    final title = _requireString(json, 'title');
    final supportedWorkspaces = _requireIntList(json, 'supportedWorkspaces');
    final viewModelBinding = _requireString(json, 'viewModelBinding');
    final panelsJson = json['panels'];
    final panels = panelsJson == null
        ? null
        : PanelComposition.fromJson(panelsJson as Map<String, dynamic>, key);
    final textKey = readTextKey(json, key);
    return SurfaceDef(
      key: key,
      schemaVersion: schemaVersion,
      uix: uix,
      bar: _readBar(json, key, Bar.fromJson),
      title: title,
      supportedWorkspaces: supportedWorkspaces,
      viewModelBinding: viewModelBinding,
      panels: panels,
      textKey: textKey,
    );
  }
}

/// @deprecated Use [SurfaceDef] instead. Removed in next major version.
typedef FullViewDef = SurfaceDef;

/// Panel composition for desktop and mobile layouts.
final class PanelComposition {
  const PanelComposition({required this.desktop, required this.mobile});

  final DesktopPanels desktop;
  final MobilePanels mobile;

  factory PanelComposition.fromJson(Map<String, dynamic> json, String parent) {
    final desktopJson = json['desktop'];
    final mobileJson = json['mobile'];
    if (desktopJson == null || mobileJson == null) {
      throw FormatException('$parent.panels: desktop and mobile are required');
    }
    return PanelComposition(
      desktop: DesktopPanels.fromJson(
        desktopJson as Map<String, dynamic>,
        parent,
      ),
      mobile: MobilePanels.fromJson(mobileJson as Map<String, dynamic>, parent),
    );
  }
}

/// Desktop panel slots (left, center, right).
final class DesktopPanels {
  const DesktopPanels({
    this.left,
    this.center,
    this.right,
    this.collectionRole = 'minor',
    this.relatedQueryId,
    this.relatedModelId,
    this.relatedParentField,
    this.relatedTableQueryId,
    this.relatedMapModelId,
    this.relatedMapQueryId,
    this.relatedMapOwnerKind,
    this.relatedItemsQueryId,
    this.relatedItemsKind,
  });

  final String? left;
  final String? center;
  final String? right;

  /// Presentation of a Collection in this Surface: list or table.
  final String collectionRole;
  final int? relatedQueryId;
  final int? relatedModelId;
  final String? relatedParentField;
  final int? relatedTableQueryId;
  final int? relatedMapModelId;
  final int? relatedMapQueryId;
  final String? relatedMapOwnerKind;
  final int? relatedItemsQueryId;
  final String? relatedItemsKind;

  factory DesktopPanels.fromJson(Map<String, dynamic> json, String parent) {
    final role = json['collectionRole'] ?? 'minor';
    if (role != 'major' && role != 'minor') {
      throw FormatException(
        '$parent.panels.desktop.collectionRole: Expected major or minor',
      );
    }
    final query = json['relatedQueryId'];
    final model = json['relatedModelId'];
    final parentField = json['relatedParentField'];
    final tableQuery = json['relatedTableQueryId'];
    final mapModel = json['relatedMapModelId'];
    final mapQuery = json['relatedMapQueryId'];
    final mapOwnerKind = json['relatedMapOwnerKind'] ?? 'model';
    final itemsQuery = json['relatedItemsQueryId'];
    final itemsKind = json['relatedItemsKind'];
    if ((itemsQuery != null || itemsKind != null) &&
        (itemsQuery is! int ||
            itemsQuery <= 0 ||
            !{
              'table_columns',
              'model_fields',
              'field_columns',
              'column_fields',
            }.contains(itemsKind) ||
            mapQuery == null)) {
      throw FormatException(
        '$parent.panels.desktop: Invalid related items binding',
      );
    }
    if (json.containsKey('relatedMapOwnerKind') &&
        (mapModel == null || mapQuery == null)) {
      throw FormatException(
        '$parent.panels.desktop.relatedMapOwnerKind: Requires a MapX model and query',
      );
    }
    if ((query != null || model != null) &&
        (query is! int ||
            query <= 0 ||
            model is! int ||
            model <= 0 ||
            json['right'] is! String)) {
      throw FormatException(
        '$parent.panels.desktop: Related Panel requires a slot and positive query and model IDs',
      );
    }
    if (parentField != null &&
        (query == null ||
            parentField is! String ||
            parentField.trim().isEmpty)) {
      throw FormatException(
        '$parent.panels.desktop.relatedParentField: Expected a field code and a Related Panel',
      );
    }
    if (tableQuery != null &&
        (query == null || tableQuery is! int || tableQuery <= 0)) {
      throw FormatException(
        '$parent.panels.desktop.relatedTableQueryId: Expected a positive query ID and a Related Panel',
      );
    }
    if ((mapModel != null || mapQuery != null) &&
        (mapModel is! int ||
            mapModel <= 0 ||
            mapQuery is! int ||
            mapQuery <= 0 ||
            mapOwnerKind is! String ||
            !{
              'model',
              'table',
              'query',
              'field',
              'column',
            }.contains(mapOwnerKind) ||
            json['right'] is! String)) {
      throw FormatException(
        '$parent.panels.desktop: MapX Related requires a slot and positive model and query IDs',
      );
    }
    return DesktopPanels(
      left: json['left'] as String?,
      center: json['center'] as String?,
      right: json['right'] as String?,
      collectionRole: role as String,
      relatedQueryId: query as int?,
      relatedModelId: model as int?,
      relatedParentField: parentField as String?,
      relatedTableQueryId: tableQuery as int?,
      relatedMapModelId: mapModel as int?,
      relatedMapQueryId: mapQuery as int?,
      relatedMapOwnerKind: mapOwnerKind as String?,
      relatedItemsQueryId: itemsQuery as int?,
      relatedItemsKind: itemsKind as String?,
    );
  }
}

/// Mobile panel flow with starting panel and transitions.
final class MobilePanels {
  const MobilePanels({required this.startingPanel, required this.transitions});

  final String startingPanel;
  final Map<String, String> transitions;

  factory MobilePanels.fromJson(Map<String, dynamic> json, String parent) {
    final startingPanel = _requireString(json, 'startingPanel', parent);
    final transitionsJson = json['transitions'];
    final transitions = <String, String>{};
    if (transitionsJson is Map<String, dynamic>) {
      for (final entry in transitionsJson.entries) {
        if (entry.value is! String) {
          throw FormatException('$parent.transitions: Expected string values');
        }
        transitions[entry.key] = entry.value as String;
      }
    }
    return MobilePanels(startingPanel: startingPanel, transitions: transitions);
  }
}

/// Developer policy for one placement. It is independent of the panel body,
/// the collection view preference and the user's workspace settings.
enum ActionBarPlacement { defaultPlacement, inline, autoHide }

final class PanelActionBarConfig {
  const PanelActionBarConfig({
    this.placement = ActionBarPlacement.defaultPlacement,
    this.showLabels = false,
  });

  final ActionBarPlacement placement;
  final bool showLabels;

  factory PanelActionBarConfig.fromJson(Object? raw, String path) {
    if (raw is! Map<String, dynamic>) {
      throw FormatException('$path: expected object');
    }
    for (final key in raw.keys) {
      if (key != 'placement' && key != 'showLabels') {
        throw FormatException('$path.$key: unexpected property');
      }
    }
    final labels = raw.containsKey('showLabels') ? raw['showLabels'] : false;
    if (labels is! bool) {
      throw FormatException('$path.showLabels: expected bool');
    }
    final value = raw.containsKey('placement') ? raw['placement'] : 'default';
    return PanelActionBarConfig(
      placement: switch (value) {
        'default' => ActionBarPlacement.defaultPlacement,
        'inline' => ActionBarPlacement.inline,
        'autoHide' => ActionBarPlacement.autoHide,
        _ => throw FormatException('$path.placement: unsupported $value'),
      },
      showLabels: labels,
    );
  }
}

/// Panel definition (partial view) with field bindings and commands.
final class PanelDef extends IUxDef {
  const PanelDef({
    required super.key,
    required super.schemaVersion,
    required super.uix,
    this._bar,
    required this.title,
    required this.dataSchemaRef,
    required this.fields,
    required this.commands,
    this.auxiliarySources = const [],
    this.collectionView,
    this.actionBar = const PanelActionBarConfig(),
    this.textKey,
  });

  static final _defaultBar = Bar(minCol: IBar.panelMinimum);
  final IBar? _bar;

  @override
  IBar get bar => _bar ?? _defaultBar;

  final String title;
  final String dataSchemaRef;
  final List<FieldBinding> fields;
  final List<CommandDef> commands;

  /// Optional configured sources resolved by the host for this panel.
  final List<RelatedSourceDef> auxiliarySources;

  /// Optional collection view configuration (schema version 3+).
  final CollectionView? collectionView;

  /// Shared by all panel kinds, overridable on a workspace placement.
  final PanelActionBarConfig actionBar;

  /// Optional text key override for localization lookup.
  final String? textKey;

  bool matchesDimensionPins(Map<String, dynamic> record) =>
      fields.every((field) => field.matchesPins(record));

  @override
  List<String> validate([Map<String, IUxDef>? registry]) {
    final errors = <String>[];
    if (uix.placement != 'panel') {
      errors.add('$key: UIX ${uix.code} is not a panel type');
    }
    if (bar.minCol < IBar.panelMinimum) {
      errors.add('$key.bar.minCol must be at least ${IBar.panelMinimum}');
    }
    final fieldKeys = fields.map((f) => f.key).toSet();
    if (fieldKeys.length != fields.length) {
      errors.add('$key.fields: Duplicate field keys');
    }
    if (schemaVersion != 1 && schemaVersion != 2 && schemaVersion != 3) {
      errors.add('$key: Only schemaVersion 1, 2, or 3 is supported');
    }
    if (schemaVersion == 1 && auxiliarySources.isNotEmpty) {
      errors.add('$key.auxiliarySources: Requires schemaVersion 2');
    }
    if (schemaVersion < 3 && collectionView != null) {
      errors.add('$key.collectionView: Requires schemaVersion 3');
    }
    if (auxiliarySources.isNotEmpty && uix.i != UIX.inspectionPanel.i) {
      errors.add(
        '$key.auxiliarySources: Only Inspection Panels support related sources',
      );
    }
    final sourceKeys = auxiliarySources.map((source) => source.key).toSet();
    if (sourceKeys.length != auxiliarySources.length) {
      errors.add('$key.auxiliarySources: Duplicate source keys');
    }
    for (final source in auxiliarySources) {
      errors.addAll(source.validate('$key.auxiliarySources'));
    }
    final commandNames = commands.map((c) => c.command).toSet();
    if (commandNames.length != commands.length) {
      errors.add('$key.commands: Duplicate command names');
    }
    if (collectionView != null) {
      errors.addAll(
        collectionView!.validate('$key.collectionView', fieldKeys.toList()),
      );
    }
    return errors;
  }

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives `panel.<key>`.
  /// Fallback is [title].
  UxTextReference textReference() {
    return UxTextReference.derived(textKey, title, [
      ['panel', key],
    ]);
  }

  factory PanelDef.fromJson(
    Map<String, dynamic> json, {
    Map<String, DimensionSet>? dimensionSets,
  }) {
    final key = _requireString(json, 'key');
    final schemaVersion = _requireInt(json, 'schemaVersion');
    if (schemaVersion != 1 && schemaVersion != 2 && schemaVersion != 3) {
      throw FormatException('$key: Only schemaVersion 1, 2, or 3 is supported');
    }
    if (schemaVersion == 1 && json.containsKey('auxiliarySources')) {
      throw FormatException('$key.auxiliarySources: Requires schemaVersion 2');
    }
    if (schemaVersion < 3 && json.containsKey('collectionView')) {
      throw FormatException('$key.collectionView: Requires schemaVersion 3');
    }
    final uixId = _requireInt(json, 'uix');
    final uix = UIX.byId(uixId);
    if (uix == null) {
      throw FormatException('$key: Unknown UIX ID $uixId');
    }
    if (uix.browsesRows && uix != UIX.collectionPanel) {
      throw FormatException('$key: This browser requires a Panel v8 body');
    }
    final title = _requireString(json, 'title');
    final dataSchemaRef = _requireString(json, 'dataSchemaRef');
    final fieldsList = _requireList(json, 'fields');
    final fields = <FieldBinding>[];
    for (final item in fieldsList) {
      if (item is! Map<String, dynamic>) {
        throw FormatException('$key.fields: Expected object');
      }
      final field = FieldBinding.fromJson(
        item,
        key,
        dimensionSets: dimensionSets,
      );
      if (field.dimensionSet != null ||
          field.dimensionStyle != null ||
          field.dimensionPins != null) {
        if (schemaVersion != 3 ||
            field.control != 'dimensional_typex_selector' ||
            field.dimensionSet == null) {
          throw FormatException(
            '$key.fields.${field.key}: Expected a version 3 dimensional selector with a dimensionSet',
          );
        }
      }
      fields.add(field);
    }
    final commandsList = _requireList(json, 'commands');
    final commands = <CommandDef>[];
    for (final item in commandsList) {
      if (item is! Map<String, dynamic>) {
        throw FormatException('$key.commands: Expected object');
      }
      commands.add(CommandDef.fromJson(item, key));
    }
    final sources = <RelatedSourceDef>[];
    if (json.containsKey('auxiliarySources')) {
      final sourceList = _requireList(json, 'auxiliarySources', key);
      for (final item in sourceList) {
        if (item is! Map<String, dynamic>) {
          throw FormatException('$key.auxiliarySources: Expected object');
        }
        sources.add(RelatedSourceDef.fromJson(item, '$key.auxiliarySources'));
      }
    }
    if (sources.isNotEmpty && uix.i != UIX.inspectionPanel.i) {
      throw FormatException(
        '$key.auxiliarySources: Only Inspection Panels support related sources',
      );
    }
    CollectionView? collectionView;
    if (json.containsKey('collectionView')) {
      final cvValue = json['collectionView'];
      if (cvValue is! Map<String, dynamic>) {
        throw FormatException('$key.collectionView: Expected object');
      }
      collectionView = CollectionView.fromJson(cvValue, '$key.collectionView');
    }
    final textKey = readTextKey(json, key);
    return PanelDef(
      key: key,
      schemaVersion: schemaVersion,
      uix: uix,
      bar: _readBar(json, key, Bar.fromJson, minimum: IBar.panelMinimum),
      title: title,
      dataSchemaRef: dataSchemaRef,
      fields: fields,
      commands: commands,
      auxiliarySources: List.unmodifiable(sources),
      collectionView: collectionView,
      actionBar: json.containsKey('actionBar')
          ? PanelActionBarConfig.fromJson(json['actionBar'], '$key.actionBar')
          : const PanelActionBarConfig(),
      textKey: textKey,
    );
  }
}

/// Declarative relationship-label source resolved by the authenticated host.
///
/// Query registration, field descriptors, authorization, and session scope must
/// be validated by the host before it uses this definition.
final class RelatedSourceDef {
  const RelatedSourceDef({
    required this.key,
    required this.kind,
    required this.relationshipQuery,
    required this.targetQuery,
    required this.relationshipType,
    required this.sourceField,
    required this.targetField,
    required this.targetIdField,
    required this.targetLabelField,
    this.label,
    this.textKey,
  });

  final String key;
  final String kind;
  final int relationshipQuery;
  final int targetQuery;
  final int relationshipType;
  final String sourceField;
  final String targetField;
  final String targetIdField;
  final String targetLabelField;
  final String? label;

  /// Optional text key override for localization lookup.
  final String? textKey;

  /// Display label, defaulting to the source key when omitted.
  String get displayLabel => label ?? key;

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives
  /// `panel.<panelKey>.source.<key>`.
  /// Fallback is [displayLabel].
  UxTextReference textReference(String panelKey) {
    return UxTextReference.derived(textKey, displayLabel, [
      ['panel', panelKey, 'source', key],
    ]);
  }

  List<String> validate(String parent) {
    final errors = <String>[];
    final path = '$parent["$key"]';
    if (key.trim().isEmpty) {
      errors.add('$parent.key: Expected non-empty string');
    }
    if (kind != 'relationship_labels') {
      errors.add('$path.kind: Unsupported source kind "$kind"');
    }
    if (relationshipQuery <= 0) {
      errors.add('$path.relationshipQuery: Expected positive integer');
    }
    if (targetQuery <= 0) {
      errors.add('$path.targetQuery: Expected positive integer');
    }
    if (relationshipType <= 0) {
      errors.add('$path.relationshipType: Expected positive integer');
    }
    for (final entry in {
      'sourceField': sourceField,
      'targetField': targetField,
      'targetIdField': targetIdField,
      'targetLabelField': targetLabelField,
    }.entries) {
      if (entry.value.trim().isEmpty) {
        errors.add('$path.${entry.key}: Expected non-empty string');
      }
    }
    if (label != null && label!.trim().isEmpty) {
      errors.add('$path.label: Expected non-empty string');
    }
    return errors;
  }

  factory RelatedSourceDef.fromJson(Map<String, dynamic> json, String parent) {
    final key = _requireString(json, 'key', parent);
    final path = '$parent["$key"]';
    final label = json.containsKey('label')
        ? _requireString(json, 'label', path)
        : null;
    final textKey = readTextKey(json, path);
    final source = RelatedSourceDef(
      key: key,
      kind: _requireString(json, 'kind', path),
      relationshipQuery: _requireInt(json, 'relationshipQuery', path),
      targetQuery: _requireInt(json, 'targetQuery', path),
      relationshipType: _requireInt(json, 'relationshipType', path),
      sourceField: _requireString(json, 'sourceField', path),
      targetField: _requireString(json, 'targetField', path),
      targetIdField: _requireString(json, 'targetIdField', path),
      targetLabelField: _requireString(json, 'targetLabelField', path),
      label: label,
      textKey: textKey,
    );
    final errors = source.validate(parent);
    if (errors.isNotEmpty) throw FormatException(errors.first);
    return source;
  }
}

/// @deprecated Use [PanelDef] instead. Removed in next major version.
typedef PartialViewDef = PanelDef;

/// Control definition for individual field-level UI controls.
final class ControlDef extends IUxDef {
  const ControlDef({
    required super.key,
    required super.schemaVersion,
    required super.uix,
    this.bar,
    required this.name,
    required this.dataTypes,
    this.properties,
    this.textKey,
  });

  final String name;
  @override
  final IBar? bar;
  final List<String> dataTypes;
  final Map<String, dynamic>? properties;

  /// Optional text key override for localization lookup.
  final String? textKey;

  @override
  List<String> validate([Map<String, IUxDef>? registry]) {
    final errors = <String>[];
    if (uix.placement != 'control') {
      errors.add('$key: UIX ${uix.code} is not a control type');
    }
    if (dataTypes.isEmpty) {
      errors.add('$key: At least one data type must be supported');
    }
    return errors;
  }

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives `control.<key>`.
  /// Fallback is [name].
  UxTextReference textReference() {
    return UxTextReference.derived(textKey, name, [
      ['control', key],
    ]);
  }

  factory ControlDef.fromJson(Map<String, dynamic> json) {
    final key = _requireString(json, 'key');
    final schemaVersion = _requireInt(json, 'schemaVersion');
    if (schemaVersion != 1) {
      throw FormatException('$key: Only schemaVersion 1 is supported');
    }
    final uixId = _requireInt(json, 'uix');
    final uix = UIX.byId(uixId);
    if (uix == null) {
      throw FormatException('$key: Unknown UIX ID $uixId');
    }
    final name = _requireString(json, 'name');
    final dataTypesList = _requireList(json, 'dataTypes');
    final dataTypes = <String>[];
    for (final item in dataTypesList) {
      if (item is! String) {
        throw FormatException('$key.dataTypes: Expected string values');
      }
      dataTypes.add(item);
    }
    final properties = json['properties'] as Map<String, dynamic>?;
    final textKey = readTextKey(json, key);
    return ControlDef(
      key: key,
      schemaVersion: schemaVersion,
      uix: uix,
      bar: _readBar(json, key, Bar.fromJson),
      name: name,
      dataTypes: dataTypes,
      properties: properties,
      textKey: textKey,
    );
  }
}

/// Field binding with layout and type information.
final class FieldBinding {
  const FieldBinding({
    required this.key,
    required this.label,
    required this.control,
    required this.readOnly,
    this.createOnly = false,
    this.bar,
    this.dimensionSet,
    this.resolvedDimensionSet,
    this.dimensionStyle,
    this.dimensionPins,
    this.textKey,
  });

  final String key;
  final String label;
  final String control;
  final bool readOnly;
  final bool createOnly;
  final IBar? bar;

  /// Optional dimension set name for dimensional_typex_selector control.
  final String? dimensionSet;
  final DimensionSet? resolvedDimensionSet;

  bool matchesPins(Map<String, dynamic> record) {
    final pins = dimensionPins;
    if (pins == null || pins.isEmpty) return true;
    final row = resolvedDimensionSet?.rows
        .where((r) => r.i == record[key])
        .singleOrNull;
    return row != null &&
        pins.entries.every((pin) => row.values[pin.key] == record[pin.value]);
  }

  /// Optional presentation style hint for dimensional selector.
  final String? dimensionStyle;

  /// Optional pin map from axis key to field key for dimensional selector.
  final Map<String, String>? dimensionPins;

  /// Optional text key override for localization lookup.
  final String? textKey;

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives multiple bases:
  /// 1. `panel.<panelKey>.field.<key>`
  /// 2. `field.<schemaRef>.<key>`
  ///
  /// Fallback is [label].
  UxTextReference textReference({
    required String panelKey,
    required String schemaRef,
  }) {
    return UxTextReference.derived(textKey, label, [
      ['panel', panelKey, 'field', key],
      ['field', schemaRef, key],
    ]);
  }

  /// Freeze creation-only fields when Save captures the insert. Other fields
  /// can still be edited while the request is in flight.
  bool canEdit({required Object? recordId, bool saving = false}) {
    if (readOnly || control == 'display') return false;
    if (!createOnly) return true;
    return !saving &&
        (recordId == null || recordId == 0 || recordId == BigInt.zero);
  }

  factory FieldBinding.fromJson(
    Map<String, dynamic> json,
    String parent, {
    Map<String, DimensionSet>? dimensionSets,
  }) {
    final key = _requireString(json, 'key', parent);

    final dimensionSet = json['dimensionSet'];
    if (dimensionSet != null && dimensionSet is! String) {
      throw FormatException(
        '$parent.fields[$key].dimensionSet: Expected string',
      );
    }

    final dimensionStyle = json['dimensionStyle'];
    if (dimensionStyle != null &&
        !const {'dropdown', 'combo', 'buttons'}.contains(dimensionStyle)) {
      throw FormatException(
        '$parent.fields[$key].dimensionStyle: Expected dropdown, combo or buttons',
      );
    }

    Map<String, String>? dimensionPins;
    if (json.containsKey('dimensionPins')) {
      final pinsValue = json['dimensionPins'];
      if (pinsValue is! Map<String, dynamic>) {
        throw FormatException(
          '$parent.fields[$key].dimensionPins: Expected object',
        );
      }
      dimensionPins = {};
      for (final entry in pinsValue.entries) {
        if (entry.value is! String) {
          throw FormatException(
            '$parent.fields[$key].dimensionPins.${entry.key}: Expected string value',
          );
        }
        dimensionPins[entry.key] = entry.value as String;
      }
    }

    final textKey = readTextKey(json, '$parent.fields[$key]');
    return FieldBinding(
      key: key,
      label: _requireString(json, 'label', parent),
      control: _requireString(json, 'control', parent),
      readOnly: json['readOnly'] as bool? ?? false,
      createOnly: json['createOnly'] as bool? ?? false,
      bar: _readBar(json, '$parent.fields[$key]', Bar.fromJson),
      dimensionSet: dimensionSet as String?,
      resolvedDimensionSet: dimensionSets?[dimensionSet],
      dimensionStyle: dimensionStyle as String?,
      dimensionPins: dimensionPins,
      textKey: textKey,
    );
  }
}

/// Command definition with label and operation reference.
final class CommandDef {
  const CommandDef({
    required this.command,
    required this.label,
    this.operation,
    this.textKey,
  });

  final String command;
  final String label;
  final Object? operation;

  /// Optional text key override for localization lookup.
  final String? textKey;

  /// Derive text reference for localization lookup.
  ///
  /// Uses [textKey] override if provided, otherwise derives multiple bases:
  /// 1. `panel.<panelKey>.command.<command>`
  /// 2. `command.<command>`
  ///
  /// Fallback is [label].
  UxTextReference textReference({required String panelKey}) {
    return UxTextReference.derived(textKey, label, [
      ['panel', panelKey, 'command', command],
      ['command', command],
    ]);
  }

  factory CommandDef.fromJson(Map<String, dynamic> json, String parent) {
    final command = _requireString(json, 'command', parent);
    final textKey = readTextKey(json, '$parent.command.$command');
    return CommandDef(
      command: command,
      label: _requireString(json, 'label', parent),
      operation: json['operation'],
      textKey: textKey,
    );
  }
}

// Helper functions

T? _readBar<T extends IBar>(
  Map<String, dynamic> json,
  String parent,
  T Function(Map<String, Object?>) parse, {
  int minimum = 1,
}) {
  if (!json.containsKey('bar')) return null;
  final value = json['bar'];
  if (value is! Map<String, Object?>) {
    throw FormatException('$parent.bar: Expected object');
  }
  try {
    final bar = parse({'minCol': minimum, ...value});
    if (bar.minCol < minimum) {
      throw FormatException('minCol must be at least $minimum');
    }
    return bar;
  } on FormatException catch (error) {
    throw FormatException('$parent.bar.${error.message}');
  }
}

String _requireString(Map<String, dynamic> json, String key, [String? parent]) {
  final path = parent == null ? key : '$parent.$key';
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$path: Expected non-empty string');
  }
  return value;
}

int _requireInt(Map<String, dynamic> json, String key, [String? parent]) {
  final path = parent == null ? key : '$parent.$key';
  final value = json[key];
  if (value is! int) {
    throw FormatException('$path: Expected integer');
  }
  return value;
}

List<dynamic> _requireList(
  Map<String, dynamic> json,
  String key, [
  String? parent,
]) {
  final path = parent == null ? key : '$parent.$key';
  final value = json[key];
  if (value is! List) {
    throw FormatException('$path: Expected array');
  }
  return value;
}

List<int> _requireIntList(
  Map<String, dynamic> json,
  String key, [
  String? parent,
]) {
  final list = _requireList(json, key, parent);
  final result = <int>[];
  for (final item in list) {
    if (item is! int) {
      final path = parent == null ? key : '$parent.$key';
      throw FormatException('$path: Expected array of integers');
    }
    result.add(item);
  }
  return result;
}
