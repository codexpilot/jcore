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
