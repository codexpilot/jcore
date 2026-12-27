import 'package:jcore/data.dart';
import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  test('sort Numeric by value, including equal values with unequal scales', () {
    final rows = <Map<String, dynamic>>[
      {'i': 1, 'n': Numeric.parse('10.00')},
      {'i': 3, 'n': Numeric.parse('2.00')},
      {'i': 2, 'n': Numeric.parse('2.0')},
      {'i': 4, 'n': Numeric.parse('-10.20')},
    ];
    const q = CollectionQuery(sortBy: 'n');
    expect(q.apply(rows, ['n']).map((r) => r['i']), [4, 2, 3, 1]);
    expect(
      q.withSort('n', descending: true).apply(rows, ['n']).map((r) => r['i']),
      [1, 2, 3, 4],
    );
  });
  test('nested JSONB numbers keep their values and scale', () {
    const s =
        '{"data":[[{"x":{"id":9007199254740993,"v":[12345678901234567890.123400,42,1.20e-3,-9007199254740992]}}]],'
        '"meta":[[{"i":1,"c":"m","n":"M","t":300000,"p":0,"dt":0},{"i":2,"c":"x","n":"X","t":400000,"p":1,"dt":7}]],'
        '"result":{"message":"successfull"}}';
    final obj = DataModel.decodeResponse(body: s).fieldByCode('x', 0) as Map;
    expect(obj['id'], BigInt.parse('9007199254740993'));
    expect(obj['v'][0].toString(), '12345678901234567890.123400');
    expect(obj['v'][1], isA<int>());
    expect(obj['v'][2].toString(), '0.00120');
    expect(obj['v'][3], BigInt.parse('-9007199254740992'));
    expect(() => obj['v'].clear(), throwsUnsupportedError);
  });
}
