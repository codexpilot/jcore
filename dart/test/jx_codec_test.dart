import 'dart:convert';

import 'package:jcore/data.dart';
import 'package:test/test.dart';

void main() {
  group('JxCodec request envelope', () {
    test('encodes an empty read with one data array', () {
      expect(JxCodec.encodeRequest({}, [], []), {'data': []});
    });

    test('encodes operation arguments in one-property objects', () {
      expect(JxCodec.encodeRequest({'limit': 5, 'active': true}, [], []), {
        'op': [
          {'limit': 5},
          {'active': true},
        ],
        'data': [],
      });
    });

    test('preserves exact INT64 and NUMERIC values in nested write rows', () {
      final request = JxCodec.encodeRequest(
        {'i': BigInt.parse('9007199254740993')},
        [
          {
            'i': BigInt.parse('9223372036854775807'),
            'amount': Numeric('1234.5000'),
            'count': Numeric('9007199254740993'),
            'items': [
              {
                'i': BigInt.parse('-9223372036854775808'),
                'amount': Numeric('0.0100'),
              },
            ],
            'd': 1796061600123,
            't': 86_399_999,
            'note': null,
          },
        ],
        [],
      );

      expect(jsonDecode(jsonEncode(request)), {
        'op': [
          {'i': '9007199254740993'},
        ],
        'data': [
          {
            'i': '9223372036854775807',
            'amount': '1234.5000',
            'count': '9007199254740993',
            'items': [
              {'i': '-9223372036854775808', 'amount': '0.0100'},
            ],
            'd': 1796061600123,
            't': 86_399_999,
            'note': null,
          },
        ],
      });
    });
  });

  group('JxTable exact scalar decoding', () {
    const meta = Meta(
      i: 1,
      d: 0,
      c: 'model',
      n: 'Model',
      mtx: 310000,
      schema: [
        {
          1: MetaField(c: 'i', n: 'ID', dtxi: 3),
          2: MetaField(c: 'amount', n: 'Amount', dtxi: 20000),
        },
      ],
    );

    test('decodes signed INT64 boundaries and decimal scales', () {
      final table = JxTable.fromJson(
        meta: meta,
        body:
            '{"data":[[{"i":"9223372036854775807","amount":"1234.5000"},'
            '{"i":"-9223372036854775808","amount":"9007199254740993"}]],'
            '"parents":[[]]}',
      );

      expect(table.fieldById(0, 0, 1), BigInt.parse('9223372036854775807'));
      expect(table.fieldById(0, 1, 1), BigInt.parse('-9223372036854775808'));
      expect(table.fieldById(0, 0, 2).toString(), '1234.5000');
      final count = table.fieldById(0, 1, 2) as Numeric;
      expect(count.scale, 0);
      expect(count.toBigInt(), BigInt.parse('9007199254740993'));
    });

    test('keeps sparse, null, and mixed JSON fields distinct', () {
      final table = JxTable.fromJson(
        meta: meta,
        body:
            '{"data":[[{"i":"1","amount":"123.0000",'
            '"details":{"amount":"description","codes":[]}},'
            '{"i":"2","amount":null},{"i":"3"}]],"parents":[[]]}',
      );

      expect(table.fieldById(0, 0, 2).toString(), '123.0000');
      expect(table.fieldByCode(0, 0, 'details'), {
        'amount': 'description',
        'codes': [],
      });
      expect(table.rowAt(0, 1), containsPair('amount', null));
      expect(table.rowAt(0, 2), isNot(contains('amount')));
    });

    test('rejects malformed NUMERIC values', () {
      expect(
        () => JxTable.fromJson(
          meta: meta,
          body: '{"data":[[{"i":"1","amount":"3.14.15"}]],"parents":[[]]}',
        ),
        throwsFormatException,
      );
    });
  });
}
