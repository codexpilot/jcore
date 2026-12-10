import 'package:jcore/data.dart';
import 'package:test/test.dart';

const _m1 = '{"i":10,"c":"invoice","n":"Invoice","t":370000,"p":0,"dt":0}';
const _i1 = '{"i":1,"c":"i","n":"ID","t":400000,"p":10,"dt":3}';
const _amount =
    '{"i":2,"c":"amount","n":"Amount","t":400000,"p":10,"dt":20000}';
const _n = '{"i":3,"c":"n","n":"Name","t":400000,"p":10,"dt":10000}';

void main() {
  test('decodes a normal result with positional rows', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"i":9007199254740993,"amount":1234.5000,"n":"Invoice"}]],'
          '"meta":[[$_m1,$_i1,$_amount,$_n]],"result":{"message":"successfull"}}',
    );

    expect(model.data.length, 1);
    expect(model.data[0], isA<List<dynamic>>());
    expect(model.fieldByCode('i', 0), BigInt.parse('9007199254740993'));
    expect(model.fieldByCode('amount', 0).toString(), '1234.5000');
    expect(model.fieldByCode('n', 0), 'Invoice');
    expect(model.meta[0].isModelX, isTrue);
    expect(model.meta[1].c, 'i');
    expect(model.meta[2].c, 'amount');
    expect(model.meta[3].c, 'n');
  });

  test('field accessor methods work correctly', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"i":9007199254740993,"amount":1234.5000}]],'
          '"meta":[[$_m1,$_i1,$_amount]],"result":{"message":"successfull"}}',
    );

    expect(model.fieldByCode('i', 0), BigInt.parse('9007199254740993'));
    expect(model.fieldById(1, 0), BigInt.parse('9007199254740993'));
    expect(model.fieldByCode('amount', 0).toString(), '1234.5000');
    expect(model.fieldById(2, 0).toString(), '1234.5000');
    expect(model.fieldByCode('unknown', 0), isNull);
    expect(model.fieldById(999, 0), isNull);
    expect(model.columnIndexByCode('i'), 0);
    expect(model.columnIndexByCode('amount'), 1);
    expect(model.columnIndexByCode('unknown'), -1);
    expect(model.columnIndexById(1), 0);
    expect(model.columnIndexById(2), 1);
    expect(model.columnIndexById(999), -1);
  });

  test('composed results require decodeComposedResponse', () {
    expect(
      () => DataModel.decodeResponse(
        body:
            '{"data":[[{"i":1}],[{"i":2}]],'
            '"meta":[[$_m1,$_i1],[$_m1,$_i1]],"result":{"message":"successfull"}}',
      ),
      throwsFormatException,
    );
  });

  test('decodes exact INT64 and NUMERIC values', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"i":9007199254740993,"amount":1234.5000}]],'
          '"meta":[[$_m1,$_i1,$_amount]],"result":{"message":"successfull"}}',
    );

    expect(model.fieldByCode('i', 0), BigInt.parse('9007199254740993'));
    expect(model.fieldByCode('amount', 0).toString(), '1234.5000');
  });

  test('data and meta are immutable', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"i":1}]],'
          '"meta":[[$_m1,$_i1]],"result":{"message":"successfull"}}',
    );

    expect(() => model.data.clear(), throwsUnsupportedError);
    expect(() => model.data[0].clear(), throwsUnsupportedError);
    expect(() => model.meta.clear(), throwsUnsupportedError);
  });

  test('nested values are independent, read-only snapshots', () {
    final exactId = BigInt.parse('9007199254740993');
    final amount = Numeric.parse('1234.5000');
    final nestedRow = <String, dynamic>{'name': 'original', 'id': exactId};
    final values = <dynamic>[nestedRow, null, amount];
    final object = <String, dynamic>{'items': values, 'enabled': true};
    final model = DataModel(
      data: [
        [object],
      ],
    );

    nestedRow['name'] = 'changed';
    values.add('new item');
    object['enabled'] = false;

    final snapshot = model.data[0][0] as Map<String, dynamic>;
    final snapshotItems = snapshot['items'] as List<dynamic>;
    final snapshotRow = snapshotItems[0] as Map<String, dynamic>;
    expect(snapshot['enabled'], isTrue);
    expect(snapshotItems, hasLength(3));
    expect(snapshotRow['name'], 'original');
    expect(snapshotRow['id'], exactId);
    expect(snapshotItems[1], isNull);
    expect(snapshotItems[2], amount);
    expect(() => snapshot['enabled'] = false, throwsUnsupportedError);
    expect(() => snapshotItems.add('new item'), throwsUnsupportedError);
    expect(() => snapshotRow['name'] = 'changed', throwsUnsupportedError);
  });

  test('retains scalar list types in nested snapshots', () {
    final ids = <int>[1, 2];
    final labels = <String>['one'];
    final model = DataModel(
      data: [
        [ids, labels],
      ],
    );

    expect(model.data[0][0], isA<List<int>>());
    expect(model.data[0][1], isA<List<String>>());
    ids.add(3);
    expect(model.data[0][0], [1, 2]);
    expect(
      () => (model.data[0][1] as List<String>).add('two'),
      throwsUnsupportedError,
    );
  });

  test('decodes empty query result with single empty table', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[]],"meta":[[$_m1,$_i1]],"result":{"message":"successfull"}}',
    );

    expect(model.data, isEmpty); // No rows
    expect(model.meta, hasLength(2)); // ModelX + 1 FieldX
  });

  test('handles descriptorless system responses', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"version":"1.0.0","status":"ok"}]],'
          '"meta":[[]],"result":{"message":"successfull"}}',
    );

    expect(model.data, hasLength(1)); // One row
    expect(model.data[0], hasLength(2)); // Two columns
    expect(model.meta, isEmpty); // No descriptors
  });

  test('rejects malformed envelopes', () {
    const invalid = [
      '{"data":[[]],"parents":[[]]}',
      '{"data":[[]],"meta":[],"result":{"message":"successfull"}}',
      '{"data":[],"meta":[],"result":{"message":"successfull"}}',
      '{"data":[[]],"meta":[{}],"result":{"message":"success"}}',
    ];

    for (final body in invalid) {
      expect(
        () => DataModel.decodeResponse(body: body),
        throwsFormatException,
        reason: body,
      );
    }
  });

  group('projected field presence', () {
    test('rejects omitted fields in a flat result', () {
      expect(
        () => DataModel.decodeResponse(
          body:
              '{"data":[[{"i":1}]],'
              '"meta":[[$_m1,$_i1,$_n]],"result":{"message":"successfull"}}',
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('n'),
          ),
        ),
      );
    });

    test('rejects omitted fields in a composed child group', () {
      expect(
        () => DataModel.decodeComposedResponse(
          body:
              '{"data":[[{"i":1}],[{"i":2}]],'
              '"meta":[[$_m1,$_i1],[$_m1,$_i1,$_n]],'
              '"result":{"message":"successfull"}}',
        ),
        throwsFormatException,
      );
    });

    test('keeps explicit nulls and empty composed groups', () {
      final flat = DataModel.decodeResponse(
        body:
            '{"data":[[{"i":1,"n":null}]],'
            '"meta":[[$_m1,$_i1,$_n]],"result":{"message":"successfull"}}',
      );
      final composed = DataModel.decodeComposedResponse(
        body:
            '{"data":[[{"i":1,"n":null}],[],[{"i":2,"n":null}]],'
            '"meta":[[$_m1,$_i1,$_n],[$_m1,$_i1,$_n],[$_m1,$_i1,$_n]],'
            '"result":{"message":"successfull"}}',
      );

      expect(flat.rowsByCode.single, containsPair('n', null));
      expect(composed.map((model) => model.data.length), [1, 0, 1]);
      expect(composed[1].meta, hasLength(3));
      expect(composed[2].rowsByCode.single, containsPair('n', null));
    });
  });

  group('typed field bindings', () {
    test('reads typed records after binding each projection order', () {
      final first = DataModel.decodeResponse(
        body:
            '{"data":[[{"n":"Invoice","i":9007199254740993}]],'
            '"meta":[[$_m1,$_i1,$_n]],"result":{"message":"successfull"}}',
      );
      final reordered = DataModel.decodeResponse(
        body:
            '{"data":[[{"i":9007199254740993,"n":null}]],'
            '"meta":[[$_m1,$_n,$_i1]],"result":{"message":"successfull"}}',
      );

      ({BigInt id, String? name}) Function(int) bind(DataModel model) {
        final id = model.bindField<BigInt>('i', modelId: 10, dataTypeId: 3);
        final name = model.bindField<String?>(
          'n',
          modelId: 10,
          dataTypeId: 10000,
        );
        return (index) => (id: id(index), name: name(index));
      }

      final id = BigInt.parse('9007199254740993');
      final firstRow = bind(first);
      final reorderedRow = bind(reordered);
      expect(reorderedRow(0), (id: id, name: null));
      expect(firstRow(0), (id: id, name: 'Invoice'));
    });

    test('rejects the wrong model, a missing field, or a mismatched type', () {
      final model = DataModel.decodeResponse(
        body:
            '{"data":[[]],"meta":[[$_m1,$_i1]],'
            '"result":{"message":"successfull"}}',
      );

      expect(
        () => model.bindField<BigInt>('i', modelId: 11, dataTypeId: 3),
        throwsFormatException,
      );
      expect(
        () => model.bindField<String?>('n', modelId: 10, dataTypeId: 10000),
        throwsFormatException,
      );
      expect(
        () => model.bindField<int>('i', modelId: 10, dataTypeId: 2),
        throwsFormatException,
      );
    });

    test('checks row bounds and rejects an incompatible cell value', () {
      final meta = [
        Metadata(i: 10, c: 'invoice', n: 'Invoice', t: 370000, p: 0, dt: 0),
        Metadata(i: 1, c: 'i', n: 'ID', t: 400000, p: 10, dt: 3),
      ];
      final model = DataModel(
        data: [
          [BigInt.one],
        ],
        meta: meta,
      );
      final id = model.bindField<BigInt>('i', modelId: 10, dataTypeId: 3);

      expect(() => id(-1), throwsRangeError);
      expect(() => id(1), throwsRangeError);
      expect(() {
        final malformed = DataModel(
          data: [
            ['one'],
          ],
          meta: meta,
        );
        return malformed.bindField<BigInt>('i', modelId: 10, dataTypeId: 3)(0);
      }, throwsFormatException);
      expect(() {
        final malformed = DataModel(data: [[]], meta: meta);
        return malformed.bindField<BigInt>('i', modelId: 10, dataTypeId: 3)(0);
      }, throwsFormatException);
    });
  });

  test('reuses read-only keyed rows for each immutable DataModel', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"i":1,"n":"Invoice"}]],'
          '"meta":[[$_m1,$_i1,$_n]],"result":{"message":"successfull"}}',
    );

    final rows = model.rowsByCode;
    expect(rows.single, {'i': BigInt.one, 'n': 'Invoice'});
    expect(model.rowsByCode, same(rows));
    expect(model.rowsByCode.single, same(rows.single));
    expect(rows.clear, throwsUnsupportedError);
    expect(() => rows.single['n'] = 'changed', throwsUnsupportedError);
  });

  group('request-scoped pagination', () {
    const pagination =
        '"pagination":{"limit":20,"offset":40,"total":100,"has_more":true}';

    test('returns pagination beside the flat model', () {
      final result = DataModel.decodePagedResponse(
        body:
            '{"data":[[{"i":1}]],"meta":[[$_m1,$_i1]],'
            '"result":{"message":"successfull"},$pagination}',
      );

      expect(
        (
          result.pagination!.limit,
          result.pagination!.offset,
          result.pagination!.total,
          result.pagination!.hasMore,
        ),
        (20, 40, 100, true),
      );
      expect(result.model.fieldByCode('i', 0), BigInt.one);
      expect(result.model.pagination, isNull);
    });

    test('returns pagination beside ordered composed groups', () {
      final result = DataModel.decodeComposedResult(
        body:
            '{"data":[[{"i":1}],[]],"meta":[[$_m1,$_i1],[$_m1,$_i1]],'
            '"result":{"message":"successfull"},$pagination}',
      );

      expect(result.pagination!.offset, 40);
      expect(result.models.map((model) => model.data.length), [1, 0]);
      expect(result.models.map((model) => model.pagination), [null, null]);
    });
  });
}
