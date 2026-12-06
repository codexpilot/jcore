import 'package:jcore/data.dart';
import 'package:test/test.dart';

const _invoice = Meta(
  i: 1,
  d: 0,
  c: 'invoice',
  n: 'Invoice',
  mtx: 370000,
  schema: [
    {
      1: MetaField(c: 'i', n: 'ID', dt: 3),
      2: MetaField(c: 'amount', n: 'Amount', dt: 20000),
    },
    {
      3: MetaField(c: 'i', n: 'ID', dt: 3),
      4: MetaField(c: 'f', n: 'Invoice', dt: 3),
    },
    {5: MetaField(c: 'payment', n: 'Payment', dt: 3)},
  ],
);

void main() {
  test('decodes a normal result as one table with typed rows', () {
    final model = DataModel.decodeResponse(
      meta: _invoice,
      body:
          '{"data":[[{"i":9007199254740993,"amount":1234.5000},'
          '{"i":null}]],"meta":[{}],"result":{"message":"successfull"}}',
    );

    expect(model.fieldById(0, 0, 1), BigInt.parse('9007199254740993'));
    expect(model.data.single.first['amount'].toString(), '1234.5000');
    expect(model.data.single.last, containsPair('i', null));
    expect(model.schema.single.keys, [1, 2]);
  });

  test('decodes composed results as tables and keeps empty groups', () {
    final model = DataModel.decodeResponse(
      meta: _invoice,
      body:
          '{"data":[[{"i":9007199254740993}],[{"i":501,"f":9007199254740993}],'
          '[]],"meta":[{},{},{}],"result":{"message":"successfull"}}',
    );

    expect(model.data, hasLength(3));
    expect(model.fieldById(1, 0, 4), model.fieldById(0, 0, 1));
    expect(model.data[2], isEmpty);
    expect(model.schema[2].keys, [5]);
    expect(() => model.data.clear(), throwsUnsupportedError);
  });

  test('keeps one empty table for a successful query with no rows', () {
    final model = DataModel.decodeResponse(
      meta: _invoice,
      body: '{"data":[[]],"meta":[{}],"result":{"message":"successfull"}}',
    );

    expect(model.data.single, isEmpty);
  });

  test('supports Dart row keys and snapshots the table and row lists', () {
    final input = [
      [
        <dynamic, dynamic>{3: 'by ID', 'n': 'by code'},
      ],
    ];
    final model = DataModel(data: input);

    input[0][0][3] = 'changed';
    input[0].clear();
    expect(model.data[0][0][3], 'by ID');
    expect(model.data[0][0]['n'], 'by code');
    expect(() => model.data[0].clear(), throwsUnsupportedError);
    expect(() => model.data[0][0][3] = 'other', throwsUnsupportedError);
  });

  test('rejects malformed and obsolete envelopes', () {
    const invalid = [
      '{"data":[[]],"parents":[[]]}',
      '{"data":[[]],"meta":[{}],"result":{"message":"successfull"},"parents":null}',
      '{"data":[[]],"meta":[],"result":{"message":"successfull"}}',
      '{"data":[[]],"meta":[[]],"result":{"message":"successfull"}}',
      '{"data":[],"meta":[],"result":{"message":"successfull"}}',
      '{"data":[[]],"meta":[{}],"result":{"message":"success"}}',
      '{"data":[[{"i":"1"}]],"meta":[{}],"result":{"message":"successfull"}}',
    ];

    for (final body in invalid) {
      expect(
        () => DataModel.decodeResponse(meta: _invoice, body: body),
        throwsFormatException,
        reason: body,
      );
    }
  });

  test('surfaces the query error message', () {
    expect(
      () => DataModel.decodeResponse(
        meta: _invoice,
        body: '{"data":[],"meta":[],"result":{"message":"error-denied"}}',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'error-denied',
        ),
      ),
    );
  });
}
