import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  const source = <String, Object>{
    'key': 'related_tables',
    'kind': 'relationship_labels',
    'relationshipQuery': 215,
    'targetQuery': 203,
    'relationshipType': 940200,
    'sourceField': 'x1',
    'targetField': 'x2',
    'targetIdField': 'i',
    'targetLabelField': 'n',
  };
  const panel = <String, Object>{
    'key': 'table_inspection',
    'schemaVersion': 1,
    'uix': 20000,
    'title': 'Table details',
    'dataSchemaRef': 'tablex',
    'fields': <Object>[],
    'commands': <Object>[],
  };

  test('existing panel definitions have no auxiliary sources', () {
    final parsed = PanelDef.fromJson(panel);
    expect(parsed.auxiliarySources, isEmpty);
    expect(parsed.validate(), isEmpty);
  });

  test('parses an optional named relationship-label source', () {
    final parsed = PanelDef.fromJson({
      ...panel,
      'schemaVersion': 2,
      'auxiliarySources': [
        {...source, 'label': 'Related tables'},
      ],
    });
    final related = parsed.auxiliarySources.single;
    expect(related.key, 'related_tables');
    expect(related.displayLabel, 'Related tables');
    expect(related.kind, 'relationship_labels');
    expect(related.relationshipQuery, 215);
    expect(related.targetQuery, 203);
    expect(related.relationshipType, 940200);
    expect(related.sourceField, 'x1');
    expect(related.targetField, 'x2');
    expect(related.targetIdField, 'i');
    expect(related.targetLabelField, 'n');
    expect(parsed.validate(), isEmpty);
    expect(() => parsed.auxiliarySources.clear(), throwsUnsupportedError);
  });

  test('version 1 rejects the extension instead of ignoring it', () {
    expect(
      () => PanelDef.fromJson({
        ...panel,
        'auxiliarySources': [source],
      }),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Requires schemaVersion 2'),
        ),
      ),
    );
  });

  test('defaults an omitted label to the source key', () {
    final parsed = PanelDef.fromJson({
      ...panel,
      'schemaVersion': 2,
      'auxiliarySources': [source],
    });
    expect(parsed.auxiliarySources.single.displayLabel, 'related_tables');
  });

  test('rejects malformed and unsupported source definitions', () {
    final invalid = <Map<String, Object?>>[
      {...source, 'kind': 'unknown'},
      {...source, 'relationshipQuery': 0},
      {...source, 'targetQuery': -1},
      {...source, 'relationshipType': 0},
      {...source, 'sourceField': ''},
      {...source, 'targetField': null},
      {...source, 'targetIdField': ''},
      {...source, 'targetLabelField': ''},
      {...source, 'label': ''},
      {...source}..remove('relationshipQuery'),
    ];
    for (final badSource in invalid) {
      expect(
        () => PanelDef.fromJson({
          ...panel,
          'schemaVersion': 2,
          'auxiliarySources': [badSource],
        }),
        throwsFormatException,
        reason: '$badSource',
      );
    }
    for (final badList in [
      null,
      'bad',
      [1],
    ]) {
      expect(
        () => PanelDef.fromJson({
          ...panel,
          'schemaVersion': 2,
          'auxiliarySources': badList,
        }),
        throwsFormatException,
      );
    }
  });

  test('rejects related sources on non-inspection panels', () {
    for (final panelType in [
      UIX.collectionPanel,
      UIX.formPanel,
      UIX.recordSurface,
    ]) {
      expect(
        () => PanelDef.fromJson({
          ...panel,
          'schemaVersion': 2,
          'uix': panelType.i,
          'auxiliarySources': [source],
        }),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Only Inspection Panels'),
          ),
        ),
      );
      final constructed = PanelDef(
        key: 'unsupported',
        schemaVersion: 2,
        uix: panelType,
        title: 'Unsupported',
        dataSchemaRef: 'tablex',
        fields: const [],
        commands: const [],
        auxiliarySources: [RelatedSourceDef.fromJson(source, 'test')],
      );
      expect(
        constructed.validate(),
        contains(
          'unsupported.auxiliarySources: Only Inspection Panels support related sources',
        ),
      );
    }
  });

  test('validation reports duplicate sources with the panel path', () {
    final parsed = PanelDef.fromJson({
      ...panel,
      'schemaVersion': 2,
      'auxiliarySources': [source, source],
    });
    expect(
      parsed.validate(),
      contains('table_inspection.auxiliarySources: Duplicate source keys'),
    );
  });
}
