part of 'panel_workspace.dart';

/// Read-only projections. Every field named here must be visible in this
/// particular body, including when switching to a smaller layout.
sealed class BrowserBody {
  const BrowserBody(this.titleField);
  final String titleField;

  static BrowserBody _read(
    _Node body,
    UIX type,
    List<String> fields,
    PanelModelContract model,
  ) {
    const common = {'fields', 'verticalScroll', 'titleField'};
    String field(String key) {
      final name = body.text(key);
      if (!fields.contains(name)) body.fail(key, 'not in body fields');
      return name;
    }

    final title = field('titleField');
    if (type == UIX.explorerPanel) {
      body.only({...common, 'parentField', 'groupFields'});
      if (body.has('parentField') == body.has('groupFields')) {
        body.fail('parentField', 'choose a parent field or a grouping path');
      }
      final groups = body.has('groupFields')
          ? body.strings('groupFields')
          : const <String>[];
      if (!fields.toSet().containsAll(groups)) {
        body.fail('groupFields', 'not in body fields');
      }
      return ExplorerBody(
        title,
        body.has('parentField') ? field('parentField') : null,
        List.unmodifiable(groups),
      );
    }
    if (type == UIX.diagramPanel) {
      body.only({
        ...common,
        'sourceField',
        'targetField',
        'sourceLabelField',
        'targetLabelField',
      });
      final source = field('sourceField');
      final target = field('targetField');
      if (source == target) {
        body.fail('targetField', 'expected distinct endpoint fields');
      }
      final mapx =
          model.owner.c == 'mapx' &&
          {source, target}.containsAll(const ['x1', 'x2']);
      if (mapx && !model.fields.containsKey('mpx')) {
        body.fail('sourceField', 'MapX endpoints require projected field mpx');
      }
      return DiagramBody._(
        title,
        source,
        target,
        body.has('sourceLabelField') ? field('sourceLabelField') : null,
        body.has('targetLabelField') ? field('targetLabelField') : null,
        mapx,
      );
    }
    body.only(common);
    if (fields.length < 2) {
      body.fail('fields', 'include at least one detail field');
    }
    return ExpandableListViewBody(title);
  }
}

/// Group flat records by a path of fields, or follow parent IDs within a model.
final class ExplorerBody extends BrowserBody {
  const ExplorerBody(super.titleField, this.parentField, this.groupFields);
  final String? parentField;
  final List<String> groupFields;
}

/// Each row describes a directed edge. The row ID, never the endpoint pair,
/// identifies a relationship, including parallel links and self-references.
final class DiagramBody extends BrowserBody {
  const DiagramBody._(
    super.titleField,
    this.sourceField,
    this.targetField,
    this.sourceLabelField,
    this.targetLabelField,
    this._mapx,
  );
  final String sourceField, targetField;
  final String? sourceLabelField, targetLabelField;
  final bool _mapx;

  /// Keep identity separate from the optional display labels. Ordinary
  /// diagrams keep their original IDs, including zero and string values.
  (Object, Object)? endpoints(Map<String, dynamic> row) {
    if (_mapx) {
      final pair = MapXOwnerMatcher.diagramEndpoints(row);
      if (pair == null || sourceField == 'x1') return pair;
      return (pair.$2, pair.$1);
    }
    final source = row[sourceField], target = row[targetField];
    return source == null || target == null ? null : (source, target);
  }
}

/// Fields other than the title appear in declaration order below the summary.
final class ExpandableListViewBody extends BrowserBody {
  const ExpandableListViewBody(super.titleField);
}
