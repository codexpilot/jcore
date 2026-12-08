import 'dart:convert';

import 'package:jcore/data.dart';
import 'package:test/test.dart';

const _model = {
  'i': 501,
  'c': 'customer',
  'n': 'Customer',
  't': 300000,
  'p': 0,
  'dt': 0,
};
const _name = {
  'i': 501001,
  'c': 'n',
  'n': 'Name',
  't': 400000,
  'p': 501,
  'dt': 10000,
};
final _email = {..._name, 'i': 501002, 'c': 'email', 'n': 'Email'};
final _invoice = {
  'i': 502,
  'c': 'invoice',
  'n': 'Invoice',
  't': 300000,
  'p': 0,
  'dt': 0,
};
final _invoiceId = {
  'i': 502001,
  'c': 'i',
  'n': 'ID',
  't': 400000,
  'p': 502,
  'dt': 3,
};

String _body(Object data, Object meta, {String message = 'successfull'}) =>
    jsonEncode({
      'data': data,
      'meta': meta,
      'result': {'message': message},
    });

void main() {
  test('decodes composed query as List<DataModel> with one per group', () {
    final models = DataModel.decodeComposedResponse(
      body: _body(
        [
          [
            {'n': 'Alice'},
          ],
          [
            {'email': 'ada@example.com'},
          ],
        ],
        [
          [_model, _name],
          [_model, _email],
        ],
      ),
    );

    expect(models, hasLength(2));
    expect(models[0].meta[0].c, 'customer');
    expect(models[0].meta[1].c, 'n');
    expect(models[0].fieldByCode('n', 0), 'Alice');
    expect(models[1].meta[0].c, 'customer');
    expect(models[1].meta[1].c, 'email');
    expect(models[1].fieldByCode('email', 0), 'ada@example.com');
  });

  test('repeated ModelX with different projections get separate models', () {
    final models = DataModel.decodeComposedResponse(
      body: _body(
        [
          [
            {'n': 'Alice'},
          ],
          [
            {'email': 'alice@example.com'},
          ],
        ],
        [
          [_model, _name],
          [_model, _email],
        ],
      ),
    );

    expect(models[0].meta[0].i, 501); // Same ModelX
    expect(models[1].meta[0].i, 501); // Same ModelX
    expect(models[0].meta.map((m) => m.c), ['customer', 'n']);
    expect(models[1].meta.map((m) => m.c), ['customer', 'email']);
  });

  test('empty groups retained in List<DataModel>', () {
    final models = DataModel.decodeComposedResponse(
      body: _body(
        [
          [
            {'n': 'Alice'},
          ],
          [],
        ],
        [
          [_model, _name],
          [_invoice, _invoiceId],
        ],
      ),
    );

    expect(models, hasLength(2));
    expect(models[0].data, hasLength(1));
    expect(models[1].data, isEmpty); // Empty group retained
    expect(models[1].meta[0].c, 'invoice');
  });

  test('uses the descriptor type for exact values and Boolean fields', () {
    final descriptors = jsonEncode([
      [
        _model,
        {..._name, 'i': 501003, 'c': 'i', 'dt': 3},
        {..._name, 'i': 501004, 'c': 'amount', 'dt': 20000},
        {..._name, 'i': 501005, 'c': 'active', 'dt': 0},
      ],
    ]);
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"i":9007199254740993,"amount":1234.5000,"active":true}]],'
          '"meta":$descriptors,"result":{"message":"successfull"}}',
    );

    expect(model.fieldById(501003, 0), BigInt.parse('9007199254740993'));
    expect(model.fieldById(501004, 0).toString(), '1234.5000');
    expect(model.fieldById(501005, 0), isTrue);
  });

  test('decodes arrays using their FieldX element type', () {
    final descriptors = jsonEncode([
      [
        _model,
        {..._name, 'i': 501003, 'c': 'ids', 'dt': 3},
        {..._name, 'i': 501004, 'c': 'amounts', 'dt': 20000},
        {..._name, 'i': 501005, 'c': 'empty', 'dt': 3},
      ],
    ]);
    final model = DataModel.decodeResponse(
      body:
          '{"data":[[{"ids":[9007199254740993,0,null,[9223372036854775807]],'
          '"amounts":[1234.5000,0.0000,null,[9007199254740993.1250]],'
          '"empty":[]}]],'
          '"meta":$descriptors,"result":{"message":"successfull"}}',
    );

    final ids = model.fieldByCode('ids', 0) as List<dynamic>;
    expect(ids[0], BigInt.parse('9007199254740993'));
    expect(ids[1], BigInt.zero);
    expect(ids[2], isNull);
    expect(
      (ids[3] as List<dynamic>).single,
      BigInt.parse('9223372036854775807'),
    );
    final amounts = model.fieldByCode('amounts', 0) as List<dynamic>;
    expect(amounts[0].toString(), '1234.5000');
    expect(amounts[1].toString(), '0.0000');
    expect(amounts[2], isNull);
    expect(
      (amounts[3] as List<dynamic>).single.toString(),
      '9007199254740993.1250',
    );
    expect(model.fieldByCode('empty', 0), isEmpty);
  });

  test('rejects invalid typed array elements', () {
    final body = _body(
      [
        [
          {
            'ids': [1, '2'],
          },
        ],
      ],
      [
        [
          _model,
          {..._name, 'i': 501003, 'c': 'ids', 'dt': 3},
        ],
      ],
    );
    expect(() => DataModel.decodeResponse(body: body), throwsFormatException);
  });

  test('rejects a malformed descriptor in a later table', () {
    final body = _body(
      [[], []],
      [
        [_model, _name],
        [
          _model,
          {..._email, 'p': 502},
        ],
      ],
    );
    expect(
      () => DataModel.decodeComposedResponse(body: body),
      throwsFormatException,
    );
  });

  test('rejects invalid table slots and field descriptors', () {
    final invalid = [
      [
        [_name, _model],
      ],
      [
        [
          {..._model, 'p': 3},
          _name,
        ],
      ],
      [
        [
          _model,
          {..._name, 'p': 502},
        ],
      ],
      [
        [
          _model,
          {..._name, 'dt': null},
        ],
      ],
      [
        [
          _model,
          {..._name, 'i': 501.5},
        ],
      ],
      [
        [
          _model,
          _name,
          {..._email, 'i': 501001},
        ],
      ],
      [
        [
          _model,
          _name,
          {..._name, 'i': 501002},
        ],
      ],
      [
        [_model, _name, _model],
      ],
    ];

    for (final meta in invalid) {
      final body = _body([[]], meta);
      expect(
        () => DataModel.decodeResponse(body: body),
        throwsFormatException,
        reason: body,
      );
    }
  });

  test('requires a descriptor for every returned field code', () {
    expect(
      () => DataModel.decodeResponse(
        body: _body(
          [
            [
              {'unknown': 1},
            ],
          ],
          [
            [_model, _name],
          ],
        ),
      ),
      throwsFormatException,
    );
  });

  test('rejects extra parents and reports operation errors', () {
    final valid = _body(
      [[]],
      [
        [_model, _name],
      ],
    );
    final withParents =
        '${valid.substring(0, valid.length - 1)},"parents":null}';
    expect(
      () => DataModel.decodeResponse(body: withParents),
      throwsFormatException,
    );
    expect(
      () => DataModel.decodeResponse(
        body: _body([], [], message: 'error-denied'),
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          'error-denied',
        ),
      ),
    );
  });
}
