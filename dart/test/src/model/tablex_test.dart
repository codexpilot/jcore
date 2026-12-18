import 'package:jcore/jcore.dart';
import 'package:jcore/metax.dart';
import 'package:test/test.dart';

const _table = TableX(
  i: 1,
  d: 0,
  e: 0,
  a: 1,
  dxi: 1,
  n: 'Orders',
  f: 0,
  ttx: 100342,
  c: 'orders',
);

Map<String, Object> _row(String scope, {int key = 342}) => {
  'i': 100000 + key,
  'd': 0,
  'e': 0,
  'a': 1,
  'n':
      '$scope · Auto-inc · BIGINT · ${key.isOdd ? "Recursive" : "Flat"}, log on',
  'tgi': 4,
  'k': key,
  'c': 'TABLE_S${key ~/ 100}_X4_B${key % 10}',
};

void main() {
  group('TableX sync scope', () {
    test('the API catalog and the decoder follow a renamed scope', () {
      for (final label in ['Synced-Native-Main', 'Regional / shared']) {
        final entry = TypeXEntry.fromJson(_row(label));
        final decoded = TableTypeDecoded.decode(entry.id, metadata: entry);
        final option = DimensionCatalog.fromTypeXEntries([entry]).scopes.single;

        expect(option.label, label);
        expect(option.value, label);
        expect(option.description, isNull);
        expect(decoded.syncName, label);
        expect(decoded.toString(), contains('sync=$label,'));
        expect(decoded.sync, 3);
        expect(decoded.encode(), _table.ttx);
      }
    });

    test('registry labels stay local to the current metadata snapshot', () {
      final context = DbContext();
      TableTypeDecoded read() =>
          _table.tableTypeFrom(context.types.byId(_table.ttx));

      context.types.activate([TypeX.fromJson(_row('Local catalog'))]);
      final first = read();
      context.types.activate([TypeX.fromJson(_row('Updated catalog'))]);
      expect(read().syncName, 'Updated catalog');
      expect(first.syncName, 'Local catalog');
      context.clear();
      expect(read().syncName, 'S3');
      expect(_table.toJson()['ttx'], 100342);
    });

    test('missing or unusable metadata cannot supply a scope label', () {
      final row = _row('Unavailable');
      final invalid = [
        TypeXEntry.fromJson({...row, 'a': 0}),
        TypeXEntry.fromJson({...row, 'tgi': 5}),
        TypeXEntry.fromJson({...row, 'n': 'Unstructured'}),
        TypeXEntry.fromJson(_row('  ')),
      ];
      expect(DimensionCatalog.fromTypeXEntries(invalid).scopes, isEmpty);
      expect(_table.tableType.syncName, 'S3');
      for (final entry in [
        ...invalid,
        TypeXEntry.fromJson(_row('Different type', key: 343)),
      ]) {
        expect(_table.tableTypeFrom(entry).syncName, 'S3');
      }
    });

    test('scope labels do not depend on a fixed list or catalog order', () {
      final entries = [
        TypeXEntry.fromJson(_row('Synced-Native-Main')),
        TypeXEntry.fromJson(_row('Synced-Native', key: 242)),
        TypeXEntry.fromJson(_row('Synced-Native-Main', key: 343)),
      ];
      final catalog = DimensionCatalog.fromTypeXEntries(entries);
      expect(catalog.scopes.map((s) => s.label), [
        'Synced-Native',
        'Synced-Native-Main',
      ]);
      final decoded = TableTypeDecoded.decode(100242, metadata: entries[1]);
      expect(decoded.syncName, 'Synced-Native');
      expect(decoded.encode(), 100242);
    });
  });
}
