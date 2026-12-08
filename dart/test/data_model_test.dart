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

  test('decodes empty query result with single empty table', () {
    final model = DataModel.decodeResponse(
      body: '{"data":[[]],"meta":[[$_m1,$_i1]],"result":{"message":"successfull"}}',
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
}
