import 'package:jcore/src/jux/mapx_owner_matcher.dart';
import 'package:test/test.dart';

void main() {
  test('diagram keys use both container kinds and lossless IDs', () {
    final id = BigInt.parse('9007199254740993');
    (String, String)? pair(int code, {Object? target = '2'}) =>
        MapXOwnerMatcher.diagramEndpoints({
          'mpx': code,
          'x1': id,
          'x2': target,
        });
    for (final code in [910000, 920000, 930000, 840200, 1000000]) {
      expect(pair(code), isNull);
    }
    for (final invalid in [null, 0, '0', -1, 'invalid']) {
      expect(pair(940200, target: invalid), isNull);
    }
    expect(pair(940200), ('TableX $id', 'TableX 2'));
    expect(pair(951400), ('ModelX $id', 'ModelX 2'));
    expect(pair(960000), ('QueryX $id', 'QueryX 2'));
    expect(pair(973000), ('TableX $id', 'ModelX 2'));
    expect(pair(982200), ('TableX $id', 'QueryX 2'));
    expect(pair(992100), ('ModelX $id', 'QueryX 2'));
  });

  group('MapXOwnerMatcher endpoint scopes', () {
    test('matches each container kind on only its declared endpoints', () {
      const id = 9007199254740995;
      expect(
        MapXOwnerMatcher.references(
          {'mpx': 971600, 'x1': id, 'x2': 4},
          id,
          'table',
        ),
        isTrue,
      );
      expect(
        MapXOwnerMatcher.references(
          {'mpx': 971600, 'x1': id, 'x2': 4},
          id,
          'model',
        ),
        isFalse,
      );
      expect(
        MapXOwnerMatcher.references(
          {'mpx': 971600, 'x1': 4, 'x2': id},
          id,
          'model',
        ),
        isTrue,
      );

      for (final (code, first, second) in [
        (920000, id, 0),
        (950000, id, 4),
        (950000, 4, id),
        (970000, 4, id),
        (990000, id, 4),
      ]) {
        expect(
          MapXOwnerMatcher.references(
            {'mpx': code, 'x1': first, 'x2': second},
            id,
            'model',
          ),
          isTrue,
          reason: 'model endpoint for $code',
        );
      }
      for (final (code, first, second) in [
        (910000, id, 0),
        (940200, 4, id),
        (970000, id, 4),
        (980000, id, 4),
      ]) {
        expect(
          MapXOwnerMatcher.references(
            {'mpx': code, 'x1': first, 'x2': second},
            id,
            'table',
          ),
          isTrue,
          reason: 'table endpoint for $code',
        );
      }
      for (final (code, first, second) in [
        (930000, id, 0),
        (960000, id, 4),
        (960000, 4, id),
        (980000, 4, id),
        (990000, 4, id),
      ]) {
        expect(
          MapXOwnerMatcher.references(
            {'mpx': code, 'x1': first, 'x2': second},
            id,
            'query',
          ),
          isTrue,
          reason: 'query endpoint for $code',
        );
      }
    });

    test('uses typed FieldX options membership', () {
      const id = 9007199254740993;
      for (final row in [
        {
          'mpx': 920000,
          'x1': 11,
          'options': {
            'fields': [id],
          },
        },
        {
          'mpx': 953000,
          'x1': 12,
          'x2': 11,
          'options': {
            'field_pairs': [
              {'x2_field': id},
            ],
          },
        },
        {
          'mpx': 973000,
          'x1': 12,
          'x2': 11,
          'options': {
            'pairs': [
              {'field': id, 'column': 4},
            ],
          },
        },
      ]) {
        expect(
          MapXOwnerMatcher.references(row, id, 'field', parentId: 11),
          isTrue,
        );
        expect(
          MapXOwnerMatcher.references(row, id, 'field', parentId: 12),
          isFalse,
        );
        expect(
          MapXOwnerMatcher.references(row, id + 1, 'field', parentId: 11),
          isFalse,
        );
      }
      expect(
        MapXOwnerMatcher.references(
          {
            'mpx': 920000,
            'x1': 11,
            'options': {
              'fields': [id + 1],
            },
          },
          id,
          'field',
          parentId: 11,
        ),
        isFalse,
      );
    });

    test('uses typed ColumnX options membership', () {
      const id = 9007199254740995;
      for (final row in [
        {'mpx': 910000, 'x1': 11, 'options': '{"columns":[9007199254740995]}'},
        {
          'mpx': 940200,
          'x1': 11,
          'x2': 12,
          'options': {
            'column_pairs': [
              {'x1_column': id},
            ],
          },
        },
        {
          'mpx': 941300,
          'x1': 12,
          'x2': 13,
          'options': {
            'bridge_table': 11,
            'bridge_pairs': [
              {'bridge_x2_column': id},
            ],
          },
        },
        {
          'mpx': 973000,
          'x1': 11,
          'x2': 12,
          'options': {
            'pairs': [
              {'column': id, 'field': 4},
            ],
          },
        },
        {
          'mpx': 982200,
          'x1': 11,
          'options': {'column': id},
        },
      ]) {
        expect(
          MapXOwnerMatcher.references(row, id, 'column', parentId: 11),
          isTrue,
        );
        expect(
          MapXOwnerMatcher.references(row, id, 'column', parentId: 12),
          isFalse,
        );
        expect(
          MapXOwnerMatcher.references(row, id + 1, 'column', parentId: 11),
          isFalse,
        );
      }
      expect(
        MapXOwnerMatcher.references(
          {
            'mpx': 910000,
            'x1': 11,
            'options': {
              'columns': [id + 1],
            },
          },
          id,
          'column',
          parentId: 11,
        ),
        isFalse,
      );
    });

    test('the third TableX is an owner only for a bridge rule', () {
      const row = {
        'mpx': 941300,
        'x1': 11,
        'x2': 12,
        'options': {'bridge_table': 13},
      };
      for (final id in [11, 12, 13]) {
        expect(MapXOwnerMatcher.references(row, id, 'table'), isTrue);
      }
      expect(MapXOwnerMatcher.references(row, 14, 'table'), isFalse);
      expect(
        MapXOwnerMatcher.references({...row, 'mpx': 941100}, 13, 'table'),
        isFalse,
      );
      expect(MapXOwnerMatcher.references(row, 13, 'model'), isFalse);
    });

    test('includes MapX IDs explicitly linked from QueryX', () {
      expect(
        MapXOwnerMatcher.references(
          {'i': 51, 'mpx': 910000, 'x1': 9, 'x2': 0},
          9,
          'query',
          explicitMapIds: [51],
        ),
        isTrue,
      );
      expect(
        MapXOwnerMatcher.references(
          {'i': 52, 'mpx': 910000, 'x1': 9, 'x2': 0},
          9,
          'query',
          explicitMapIds: [51],
        ),
        isFalse,
      );
    });

    test('rejects malformed data and unknown owners', () {
      expect(
        MapXOwnerMatcher.references(
          {'mpx': 920000, 'x1': 11, 'options': '{not json'},
          3,
          'field',
          parentId: 11,
        ),
        isFalse,
      );
      expect(
        MapXOwnerMatcher.references(
          {'mpx': 971600, 'x1': 3, 'x2': 3},
          3,
          'mapx',
        ),
        isFalse,
      );
    });
  });
}
