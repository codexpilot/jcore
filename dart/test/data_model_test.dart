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
  test('decodes a normal result as one model with typed rows', () {
    final models = DataModel.decodeResponse(
      meta: _invoice,
      body:
          '{"data":[[{"i":9007199254740993,"amount":1234.5000},'
          '{"i":null}]],"meta":[{}],"result":{"message":"successfull"}}',
    );

    final model = models.single;
    expect(model.fieldById(0, 1), BigInt.parse('9007199254740993'));
    expect(model.rows.first['amount'].toString(), '1234.5000');
    expect(model.rows.last, containsPair('i', null));
    expect(model.schema.keys, [1, 2]);
  });

  test('decodes composed results as models and keeps empty groups', () {
    final models = DataModel.decodeResponse(
      meta: _invoice,
      body:
          '{"data":[[{"i":9007199254740993}],[{"i":501,"f":9007199254740993}],'
          '[]],"meta":[{},{},{}],"result":{"message":"successfull"}}',
    );

    expect(models, hasLength(3));
    expect(models[1].fieldById(0, 4), models[0].fieldById(0, 1));
    expect(models[2].rows, isEmpty);
    expect(models[2].schema.keys, [5]);
    expect(() => models.clear(), throwsUnsupportedError);
  });

  test('keeps one empty model for a successful query with no rows', () {
    final models = DataModel.decodeResponse(
      meta: _invoice,
      body: '{"data":[[]],"meta":[{}],"result":{"message":"successfull"}}',
    );

    expect(models.single.rows, isEmpty);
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
