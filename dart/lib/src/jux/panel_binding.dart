part of 'panel_workspace.dart';

/// Host authorization for one field of a particular write operation.
/// A returned field alone grants no write access.
final class PanelEditGrant {
  const PanelEditGrant({
    required this.controls,
    this.defaultControl,
    this.catalog,
    this.mandatory = const {},
    this.initialValue,
    this.validate,
  });

  final Set<String> controls;
  final String? defaultControl;
  final PanelCatalog? catalog;
  final Set<PanelRule> mandatory;
  final Object? initialValue;

  /// Host-only cross-field rule, evaluated against the complete typed draft.
  final String? Function(Map<String, dynamic> draft, PanelContent form)?
  validate;

  String resolve(String requested, int type) {
    final selected = requested == 'auto'
        ? defaultControl ?? controls.singleOrNull
        : requested;
    if (selected == null ||
        !controls.contains(selected) ||
        selected == 'auto' ||
        selected == 'display') {
      throw const FormatException('expected an unambiguous authorized editor');
    }
    final valid = switch (selected) {
      'dimensional_typex_selector' ||
      'typex_selector' => catalog != null && const {1, 2, 3}.contains(type),
      'int64' => catalog == null && type == 3,
      'parent_model' ||
      'parent_table' ||
      'datatypex' => catalog == null && const {1, 2, 3}.contains(type),
      'text' ||
      'multiline' => catalog == null && DataTypeRegistry.isValidText(type),
      _ => false,
    };
    if (!valid) {
      throw const FormatException('editor incompatible with projected type');
    }
    return selected;
  }
}

enum PanelRule {
  required,
  nonBlank;

  bool accepts(Object? value) => switch (this) {
    required => value != null,
    nonBlank => value is String && value.trim().isNotEmpty,
  };
}

final class PanelEditor {
  PanelEditor._(this.control, this.grant, Set<PanelRule> rules)
    : rules = Set.unmodifiable({...grant.mandatory, ...rules});
  final String control;
  final PanelEditGrant grant;
  final Set<PanelRule> rules;

  static bool fitsText(int dataType, String value) {
    if (!DataTypeRegistry.isValidText(dataType)) return false;
    final max = DataTypeRegistry.decodeText(dataType);
    return max == null || value.runes.length <= max;
  }
}

/// Granted by the host. Indirect joins are resolved by the scoped service.
final class PanelRelationship {
  const PanelRelationship({
    required this.parent,
    required this.target,
    this.field,
    this.policy = RelationshipPolicy.cacheFirst,
  });

  final String parent, target;
  final String? field;
  final RelationshipPolicy policy;
}

/// Descriptors are ordered in result order, independent of FieldX IDs.
/// A host can supply these directly without any local model registry.
final class PanelModelContract {
  PanelModelContract({
    required this.read,
    required this.owner,
    required List<Metadata> projection,
    this.write,
    this.allowStandalone = true,
    Map<String, PanelEditGrant> editors = const {},
  }) : projection = List.unmodifiable(projection),
       editors = Map.unmodifiable(editors) {
    final problem = mismatch(projection, const {});
    if (problem != null) {
      throw FormatException('query.$read.$problem: invalid projection');
    }
    if (read == write || write == null && editors.isNotEmpty) {
      throw FormatException('query.$read.writeQueryId: invalid grant');
    }
  }

  final int read;
  final int? write;
  final Metadata owner;
  final bool allowStandalone;
  final List<Metadata> projection;
  final Map<String, PanelEditGrant> editors;
  late final Map<String, Metadata> fields = Map.unmodifiable({
    for (final field in projection.skip(1)) field.c: field,
  });

  /// Changes of projection ID or order require a new visit, but may still
  /// bind by code. Never return an untrusted response string as a diagnostic.
  String? mismatch(List<Metadata> result, Set<String> requiredFields) {
    if (result.isEmpty ||
        !result.first.isModelX ||
        result.first.i != owner.i ||
        result.first.c != owner.c ||
        result.first.t != owner.t) {
      return 'owner';
    }
    final seen = <String, Metadata>{};
    final ids = <int>{};
    for (final field in result.skip(1)) {
      if (!field.isFieldX ||
          field.p != owner.i ||
          field.c.trim().isEmpty ||
          seen.containsKey(field.c) ||
          !ids.add(field.i) ||
          field.dt == null ||
          !DataTypeRegistry.isValid(field.dt!)) {
        return 'projection';
      }
      seen[field.c] = field;
    }
    for (final key in {'i', ...requiredFields}) {
      final expected = fields[key];
      final actual = seen[key];
      if (expected == null ||
          actual == null ||
          expected.t != actual.t ||
          expected.dt != actual.dt &&
              !(DataTypeRegistry.isValidText(expected.dt!) &&
                  DataTypeRegistry.isValidText(actual.dt!))) {
        return key;
      }
    }
    return null;
  }
}

enum PanelIssueScope { field, panel, surface }

enum PanelIssueSeverity { info, warning, error }

/// Only presentation-safe messages and arguments cross the renderer boundary.
final class PanelIssue {
  PanelIssue({
    required this.code,
    required this.scope,
    required this.placement,
    required String fallback,
    this.field,
    this.severity = PanelIssueSeverity.error,
    this.blocking = true,
    Map<String, String> arguments = const {},
  }) : message = UxTextReference.single(code, fallback),
       arguments = Map.unmodifiable(arguments);

  final String code;
  final PanelIssueScope scope;
  final String placement;
  final String? field;
  final UxTextReference message;
  final Map<String, String> arguments;
  final PanelIssueSeverity severity;
  final bool blocking;
}
