import 'dart:convert';
import 'dart:typed_data';

import 'package:jcore/data.dart';
import 'package:jcore/jux.dart';
import 'package:jcore/src/processing/backend.dart' as engine;
import 'package:jcore/src/processing/portable.dart' as portable;
import 'package:test/test.dart';

const model = '{"i":10,"c":"m","n":"Test","t":300000,"p":0,"dt":0}';
const id = '{"i":11,"c":"i","n":"ID","t":400000,"p":10,"dt":3}';
const status = '"result":{"message":"successfull"}';

String wire(String token, [int dt = 20000]) =>
    '{"data":[[{"x":$token,"i":9007199254740993}]],"meta":[[$model,$id,'
    '{"i":12,"c":"x","n":"Test","t":400000,"p":10,"dt":$dt}]],$status}';

void main() {
  test('the platform selects the implementation without client setup', () {
    expect(engine.usesRust, const bool.fromEnvironment('dart.library.ffi'));
    expect(
      engine.decode(utf8.encode(wire('1')), true).models.single.data,
      isNotEmpty,
    );
  });
  test('session and option JSON keep ordinary maps, lists and scalars', () {
    for (final text in [
      r'{"result":{"message":"successfull"},"data":[[{"n":"a\\b","i":1}]],"meta":[[]]}',
      r'[0,1.25,1e-4,true,null,{"x":"\uFEFFfirst"}]',
      r'"\u0000"',
      'null',
      'false',
      '{"a":1,"a":2}',
    ]) {
      final bytes = utf8.encode(text);
      expect(engine.decodeJson(bytes), jsonDecode(text));
      expect(engine.decodeJson(text), jsonDecode(text));
    }
    expect(() => engine.decodeJson('[1,]'), throwsFormatException);
    expect(() => engine.decodeJson([0xff]), throwsFormatException);
  });

  DataModel parse(String s) => DataModel.decodeResponse(body: s);
  Object? x(String token, [int dt = 20000]) =>
      parse(wire(token, dt)).fieldByCode('x', 0);
  test('exact INT64, NUMERIC scale, exponent, escaped Unicode and reordered columns', () {
    for (final item in [
      ('12345678901234567890.0000012300', 20000),
      ('1.20e-3', 21909),
      ('-9223372036854775808', 3),
      ('9223372036854775807', 3),
      ('9.00e3', 3),
      (r'"é\uD83D\uDE00\n\u0000"', 10000),
      (r'"\uFEFFstart"', 10000),
      ('"SGVsbG8="', 8),
      ('null', 3),
      ('true', 0),
      ('[1,null,9007199254740993]', 3),
      ('[[0.1000],[-1.2345]]', 20000),
    ]) {
      final s = wire(item.$1, item.$2);
      final a = portable.decode(s, true).models.single, b = parse(s);
      expect(b.data.toString(), a.data.toString());
      expect(b.fieldByCode('i', 0), BigInt.parse('9007199254740993'));
      expect(
        b.fieldByCode('x', 0).runtimeType,
        a.fieldByCode('x', 0).runtimeType,
      );
    }
    expect((x('1.2300') as Numeric).scale, 4);
    expect(x('1.20e-3').toString(), '0.00120');
    expect(x('-9223372036854775808', 3), BigInt.parse('-9223372036854775808'));
  });
  test('empty main group, composed group, pagination and immutable snapshot', () {
    const s =
        '{"data":[[],[{"i":-2}]],"meta":[[$model,$id],[$model,$id]],'
        '"pagination":{"limit":20,"offset":40,"total":56,"has_more":false},$status}';
    final groups = DataModel.decodeComposedResponse(body: s);
    final detached = DataModel.decodeComposedResult(body: s);
    expect(detached.models.first.pagination, isNull);
    expect(detached.pagination?.offset, 40);
    expect(groups.first.data, isEmpty);
    expect(groups.first.pagination?.total, 56);
    expect(groups.first.pagination?.hasMore, false);
    expect(groups.last.pagination, isNull);
    expect(groups.last.data.single.single, BigInt.from(-2));
    expect(() => groups.last.data.clear(), throwsUnsupportedError);
    expect(() => groups.clear(), throwsUnsupportedError);
  });
  test('rejects bad shapes, overflow, decimals in integer columns and incomplete groups', () {
    for (final s in [
      wire('1.1', 3),
      wire('1').replaceFirst('{"message":"successfull"}', '["successfull"]'),
      wire('1').replaceFirst(model, '[10,"m","Test",300000,0,0]'),
      wire('1').replaceFirst('"data"', '"pagination":[20,0,1,false],"data"'),
      wire('01'),
      wire('1.'),
      wire('2e-'),
      wire(r'{"a":42,"\u0061":0}', 7),
      wire(r'"\q"', 10000),
      wire('9223372036854775808', 3),
      wire('-9223372036854775809', 3),
      wire('9223372036854775808.0', 3),
      wire('"1"'),
      wire('1e100001'),
      wire('1', 20102),
      wire('1').replaceFirst('"x":1,', ''),
      wire('1').replaceFirst('"x":1', '"x":1,"x":2'),
      wire('1').replaceFirst('"x":1', '"i":1'),
      wire('1').replaceFirst('"p":10', '"p":11'),
      wire('1').replaceFirst('"data"', '"parents":[],"data"'),
      wire(
        '1',
      ).replaceFirst('"data"', '"pagination":{"limit":-1,"offset":0},"data"'),
      wire('1').replaceFirst('"data"', '"data":[],"data"'),
      wire('1').replaceFirst('successfull', 'error-test'),
      '${wire('1')}{}',
      '{"data":[[{"i":1}],[{}]],"meta":[[$model,$id],[$model,$id]],$status}',
    ]) {
      expect(() => portable.decode(s, true), throwsFormatException, reason: s);
      expect(
        () => engine.decode(utf8.encode(s), true),
        throwsFormatException,
        reason: s,
      );
    }
    expect(
      () => engine.decode(Uint8List.fromList([0xff]), true),
      throwsFormatException,
    );
    expect(() => engine.decode(Uint8List(0), true), throwsFormatException);
  });
  test('retained values survive buffer release across alternating successes and failures', () {
    final saved = x('"original"', 10000);
    for (var i = 0; i < 500; i++) {
      expect(x('$i', 3), BigInt.from(i));
      expect(() => x('0.5', 3), throwsFormatException);
    }
    expect(saved, 'original');
  });

  test(
    'request values keep unquoted exact numbers, key order and escaping',
    () {
      final request = <String, dynamic>{
        'q': 203,
        'i': BigInt.parse('9007199254740993'),
        'amount': Numeric.parse('-12345678901234567890.00100'),
        'data': [
          true,
          false,
          null,
          '🎸\n"\\\u0000',
          {'k': 0.25},
          'ab' * 400,
        ],
      };
      expect(engine.encode('x\uD800'), portable.encode('x\uD800'));
      final encoded = engine.encode(request);
      expect(encoded, portable.encode(request));
      expect(
        encoded,
        contains('"i":9007199254740993,"amount":-12345678901234567890.00100'),
      );
      expect(
        () => engine.encode(double.nan),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
    },
  );

  test('return the server error even if it has no tables', () {
    expect(
      () => parse('{"result":{"message":"error-test"}}'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          'error-test',
        ),
      ),
    );
  });

  test('a descriptorless row keeps wire order and ordinary values', () {
    final result = parse(
      '{"data":[[{"z":1.25,"b":null,"a":"text"}]],"meta":[[]],$status}',
    );
    expect(result.data.single, [1.25, null, 'text']);
  });

  test('native depth limits keep the same Dart result', () {
    final raw = '${'[' * 70}9007199254740993${']' * 70}';
    expect(x(raw, 7).toString(), raw);
  });

  test('filter, direction, exact amounts, Unicode and nulls match Dart', () {
    const fields = ['amount', 'n'];
    final rows = <Map<String, dynamic>>[
      {'i': 4, 'amount': Numeric('90071992547409.93'), 'n': '\ue000'},
      {'i': 3, 'amount': Numeric('90071992547409.92'), 'n': '😀'},
      {'i': 2, 'amount': Numeric('90071992547409.92'), 'n': 'Ab'},
      {'i': 1, 'amount': null, 'n': 'aB', 'private': 'hidden'},
    ];
    for (final sort in ['amount', 'n', null]) {
      for (final needle in ['', 'ab', 'hidden', '9']) {
        for (final desc in [true, false]) {
          final q = CollectionQuery(
            filter: needle,
            sortBy: sort,
            descending: desc,
          );
          final actual = q.apply(rows, fields);
          expect(actual, portable.collection(rows, fields, needle, sort, desc));
          if (sort != null || needle.isNotEmpty) {
            expect(() => actual.clear(), throwsUnsupportedError);
          }
        }
      }
    }
    const query = CollectionQuery(sortBy: 'amount', descending: true);
    expect(query.apply(rows, fields).map((r) => r['i']), [1, 4, 2, 3]);
    rows.first['amount'] = Numeric('1234567890123456789012345.67');
    expect(query.apply(rows, fields).map((r) => r['i']), [1, 4, 2, 3]);
  });
}
