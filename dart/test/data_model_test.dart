import 'package:jcore/data.dart';
import 'package:test/test.dart';

const _m1 = '{"i":10,"c":"invoice","n":"Invoice","t":370000,"p":0,"dt":0}';
const _m2 = '{"i":11,"c":"line","n":"Line","t":300000,"p":0,"dt":0}';
const _m3 = '{"i":12,"c":"payment","n":"Payment","t":300000,"p":0,"dt":0}';
const _i1 = '{"i":1,"c":"i","n":"ID","t":400000,"p":10,"dt":3}';
const _amount =
    '{"i":2,"c":"amount","n":"Amount","t":400000,"p":10,"dt":20000}';
const _i2 = '{"i":3,"c":"i","n":"ID","t":400000,"p":11,"dt":3}';
const _f = '{"i":4,"c":"f","n":"Invoice","t":400000,"p":11,"dt":3}';
const _payment = '{"i":5,"c":"payment","n":"Payment","t":400000,"p":12,"dt":3}';

void main() {
  test('decodes a normal result as one table with typed rows', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"i":9007199254740993,"amount":1234.5000},'
          '{"i":null}]],"meta":[[$_m1,$_i1,$_amount]],"result":{"message":"successfull"}}',
    );

    expect(model.fieldById(0, 0, 1), BigInt.parse('9007199254740993'));
    expect(model.data.single.first['amount'].toString(), '1234.5000');
    expect(model.data.single.last, containsPair('i', null));
    expect(model.meta.single.skip(1).map((field) => field.i), [1, 2]);
  });

  test('decodes composed results as tables and keeps empty groups', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"i":9007199254740993}],[{"i":501,"f":9007199254740993}],'
          '[]],"meta":[[$_m1,$_i1,$_amount],[$_m2,$_i2,$_f],[$_m3,$_payment]],"result":{"message":"successfull"}}',
    );

    expect(model.data, hasLength(3));
    expect(model.fieldById(1, 0, 4), model.fieldById(0, 0, 1));
    expect(model.data[2], isEmpty);
    expect(model.meta[2].last.i, 5);
    expect(() => model.data.clear(), throwsUnsupportedError);
  });

  test('keeps one empty table for a successful query with no rows', () {
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[]],"meta":[[$_m1,$_i1]],"result":{"message":"successfull"}}',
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
      '{"data":[],"meta":[],"result":{"message":"successfull"}}',
      '{"data":[[]],"meta":[{}],"result":{"message":"success"}}',
      '{"data":[[{"i":"1"}]],"meta":[{}],"result":{"message":"successfull"}}',
    ];

    for (final body in invalid) {
      expect(
        () => DataModel.decodeResponse(body: body),
        throwsFormatException,
        reason: body,
      );
    }
  });

  test('surfaces the query error message', () {
    expect(
      () => DataModel.decodeResponse(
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
