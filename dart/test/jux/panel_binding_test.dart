import 'package:jcore/data.dart';
import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  final owner = Metadata(i: 42, c: 'items', n: 'Items', t: 300000, p: 0);
  Metadata field(int i, String c, int dt, {int parent = 42}) =>
      Metadata(i: i, c: c, n: c, t: 400000, p: parent, dt: dt);
  final id = field(1, 'i', 3);
  final name = field(8, 'title', 10000);
  final parent = field(9, 'owner', 3);
  final projection = [owner, id, name, parent];
  PanelModelContract bind(List<Metadata> meta) =>
      PanelModelContract(read: 300, owner: owner, projection: meta);

  void browser(
    int type,
    Map<String, dynamic> config, {
    Map<String, dynamic>? special,
    PanelModelContract? model,
    List<String> fields = const ['i', 'title', 'owner'],
  }) {
    final contract = model ?? bind(projection);
    PanelWorkspace.validateComponents(
      panels: [
        {
          'key': 'browse',
          'schemaVersion': 8,
          'uix': type,
          'title': 'Browser',
          'topBar': {'showAlert': true},
          'actions': [],
          'dataSchemaRef': contract.owner.c,
          'readQueryId': 300,
          'fields': [
            for (final key in fields)
              <String, dynamic>{
                'key': key,
                'control': 'display',
                'label': key,
                'readOnly': true,
              },
          ],
          'body': {
            'default': <String, dynamic>{
              'fields': fields,
              'verticalScroll': true,
              'titleField': 'title',
              ...config,
            },
            'special': ?special,
          },
        },
      ],
      actions: [],
      surfaces: [],
      dimensions: {},
      models: {contract.owner.c: contract},
      controllers: {},
      catalogs: {},
      relationships: {},
      actionContracts: [],
    ).toList();
  }

  test('only raw MapX endpoints require scope in the projection', () {
    void diagram(String code, {bool scope = false}) {
      final schema = Metadata(i: 42, c: code, n: code, t: 300000, p: 0);
      browser(
        50000,
        {'sourceField': 'x2', 'targetField': 'x1'},
        fields: ['title', 'x1', 'x2'],
        model: PanelModelContract(
          read: 300,
          owner: schema,
          projection: [
            schema,
            id,
            name,
            field(10, 'x1', 3),
            field(11, 'x2', 3),
            if (scope) field(12, 'mpx', 3),
          ],
        ),
      );
    }

    diagram('links');
    diagram('mapx', scope: true);
    expect(
      () => diagram('mapx'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'missing scope',
          contains('projected field mpx'),
        ),
      ),
    );
  });

  test('registered row browsers accept projected display fields', () {
    for (final type in [
      UIX.explorerPanel,
      UIX.diagramPanel,
      UIX.expandableListViewPanel,
    ]) {
      expect(UIX.byId(type.i), same(type));
      expect(UIX.byCode(type.code), same(type));
      expect(type.browsesRows, isTrue);
    }
    browser(
      40000,
      {
        'groupFields': ['owner', 'title'],
      },
      special: {
        'fields': ['owner', 'title'],
        'titleField': 'title',
        'parentField': 'owner',
        'verticalScroll': true,
      },
    );
    browser(50000, {
      'sourceField': 'i',
      'targetField': 'owner',
      'sourceLabelField': 'title',
    });
    browser(60000, {});
  });

  test('reject invalid or undeclared fields even in a secondary body', () {
    for (final (type, config) in <(int, Map<String, dynamic>)>[
      (40000, {}),
      (40000, {'groupFields': []}),
      (
        40000,
        {
          'groupFields': ['owner', 'owner'],
        },
      ),
      (
        40000,
        {
          'groupFields': ['owner'],
          'parentField': 'owner',
        },
      ),
      (40000, {'parentField': 'private'}),
      (50000, {'sourceField': 'owner', 'targetField': 'owner'}),
      (
        50000,
        {
          'sourceField': 'i',
          'targetField': 'owner',
          'targetLabelField': 'private',
        },
      ),
      (60000, {'titleField': 'private'}),
      (
        60000,
        {
          'fields': ['title'],
        },
      ),
      (
        60000,
        {
          'groupFields': ['owner'],
        },
      ),
    ]) {
      expect(
        () => browser(type, config),
        throwsFormatException,
        reason: '$type $config',
      );
    }
    expect(
      () => browser(
        60000,
        {},
        special: {
          'fields': ['owner', 'i'],
          'titleField': 'title',
          'verticalScroll': true,
        },
      ),
      throwsFormatException,
    );
  });

  test('action bar placement defaults and strict developer options', () {
    PanelActionBarConfig read(Object? value) =>
        PanelActionBarConfig.fromJson(value, 'form.actionBar');
    expect(
      read(<String, dynamic>{}).placement,
      ActionBarPlacement.defaultPlacement,
    );
    expect(read({'placement': 'default'}).showLabels, isFalse);
    expect(read({'placement': 'inline'}).placement, ActionBarPlacement.inline);
    final hidden = read({'placement': 'autoHide', 'showLabels': true});
    expect(hidden.placement, ActionBarPlacement.autoHide);
    expect(hidden.showLabels, isTrue);
    for (final invalid in [
      null,
      'inline',
      {'placement': null},
      {'placement': 'normal'},
      {'showLabels': 1},
      {'toggle': true},
    ]) {
      expect(
        () => read(invalid),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'path',
            contains('form.actionBar'),
          ),
        ),
      );
    }
  });

  test('binds query-local fields without model classes or sample rows', () {
    final contract = bind(projection);
    expect(contract.fields['title'], same(name));
    final changed = [owner, field(73, 'title', 10000), parent, id];
    expect(contract.mismatch(changed, {'title'}), isNull);
    final result = DataModel(
      meta: changed,
      data: [
        ['A', 4, 1],
      ],
    );
    expect(result.rowsByCode.single['title'], 'A');
    expect(contract.mismatch([owner, id, parent], {'title'}), 'title');
    expect(
      contract.mismatch([owner, id, field(8, 'title', 3), parent], {'title'}),
      'title',
    );
  });

  test('rejects a wrong owner, duplicate code or ID and missing identity', () {
    for (final broken in [
      [Metadata(i: 7, c: 'items', n: '', t: 300000, p: 0), id, name, parent],
      [owner, id, field(8, 'title', 10000, parent: 7), parent],
      [...projection, field(10, 'title', 10000)],
      [...projection, field(8, 'other', 10000)],
      [owner, id, id],
      [owner, name, parent],
    ]) {
      expect(() => bind(broken), throwsFormatException);
    }
  });

  test('auto requires a compatible default or a single authorized editor', () {
    const single = PanelEditGrant(controls: {'text'});
    const choices = PanelEditGrant(controls: {'text', 'multiline'});
    const preferred = PanelEditGrant(
      controls: {'text', 'multiline'},
      defaultControl: 'multiline',
    );
    const selector = PanelEditGrant(
      controls: {'typex_selector'},
      catalog: (group: 4, idField: 'i', labelField: 'n'),
    );
    expect(single.resolve('auto', 10000), 'text');
    expect(preferred.resolve('auto', 10000), 'multiline');
    expect(choices.resolve('text', 10000), 'text');
    expect(() => choices.resolve('auto', 10000), throwsFormatException);
    expect(() => single.resolve('multiline', 10000), throwsFormatException);
    expect(() => single.resolve('auto', 3), throwsFormatException);
    expect(
      () => selector.resolve('typex_selector', 10000),
      throwsFormatException,
    );
    expect(selector.resolve('auto', 3), 'typex_selector');
  });

  test('required uses presence and nonBlank keeps the original text', () {
    expect(PanelEditor.fitsText(10001, '😃'), isTrue);
    expect(PanelEditor.fitsText(10001, 'ab'), isFalse);
    expect(PanelRule.required.accepts(null), isFalse);
    for (final value in [0, false, '']) {
      expect(PanelRule.required.accepts(value), isTrue);
    }
    expect(PanelRule.nonBlank.accepts(null), isFalse);
    expect(PanelRule.nonBlank.accepts('  \n\t'), isFalse);
    expect(PanelRule.nonBlank.accepts(' x '), isTrue);
  });

  test('dimensional and int64 controls require compatible host grants', () {
    const type = PanelEditGrant(
      controls: {'dimensional_typex_selector'},
      catalog: (group: 4, idField: 'i', labelField: 'n'),
    );
    const missing = PanelEditGrant(controls: {'dimensional_typex_selector'});
    const interval = PanelEditGrant(controls: {'int64'});
    expect(type.resolve('auto', 3), 'dimensional_typex_selector');
    expect(() => type.resolve('auto', 10000), throwsFormatException);
    expect(() => missing.resolve('auto', 3), throwsFormatException);
    expect(interval.resolve('int64', 3), 'int64');
    expect(() => interval.resolve('int64', 2), throwsFormatException);
    expect(() => interval.resolve('text', 3), throwsFormatException);
  });
}
