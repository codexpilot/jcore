import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:jcore/data.dart';
import 'package:jcore/jcore.dart' as jcore;
import 'package:jcore/jdata.dart' as legacy_data;
import 'package:jcore/jux.dart';
import 'package:jcore/models.dart';
import 'package:test/test.dart';

void main() {
  _testDataModule();
  _testDataTypeRegistry();
  _testDataTypeMapping();
  _testNumeric();
  _testJxCodec();
  _testDbContext();
  _testDbContextQueryX();
  _testDbContextModels();
  _testRecordX();
  _testMetaX();
  _testJuxCatalog();
  _testJuxValidation();
  _testWorkspaceViewModel();
}

void _testDataModule() {
  test('data entry point exports the data registry', () {
    expect(
      DataTypeRegistry.isValid(
        DataTypeRegistry.encodeNumeric(precision: 10, scale: 2),
      ),
      isTrue,
    );
  });

  test('jdata compatibility entry point exports the data API', () {
    final int? id = legacy_data.DataTypeRegistry.fromName('INT16');
    expect(id, 1);
  });
}

void _testDataTypeRegistry() {
  group('data type registry', () {
    test('uses the assigned IDs and resolves SMALLINT aliases', () {
      const types = {
        0: 'BOOLEAN',
        1: 'SMALLINT',
        2: 'INT32',
        3: 'INT64',
        4: 'DATETIME',
        5: 'TIME',
        6: 'UUID',
        7: 'JSON',
        8: 'BINARY',
        20000: 'NUMERIC',
        10000: 'TEXT',
      };
      expect(jcore.DataTypeRegistry.types, types.keys);
      expect(() => jcore.DataTypeRegistry.types.add(9), throwsUnsupportedError);
      for (final entry in types.entries) {
        expect(jcore.DataTypeRegistry.fromId(entry.key), entry.key);
        expect(jcore.DataTypeRegistry.nameOf(entry.key), entry.value);
        expect(jcore.DataTypeRegistry.fromName(entry.value), entry.key);
      }
      expect(jcore.DataTypeRegistry.fromId(10032), isNull);
      expect(jcore.DataTypeRegistry.fromName('CUID'), isNull);
      expect(jcore.DataTypeRegistry.fromName('int16'), 1);
      expect(jcore.DataTypeRegistry.fromPostgresType('int2'), 1);
      expect(jcore.DataTypeRegistry.fromPostgresType('jsonb'), 7);
    });

    test('encodes and decodes NUMERIC precision and scale', () {
      expect(jcore.DataTypeRegistry.encodeNumeric(), 20000);
      for (final (precision, scale, id) in [
        (10, 2, 21002),
        (1, 0, 20100),
        (99, 99, 29999),
      ]) {
        expect(
          jcore.DataTypeRegistry.encodeNumeric(
            precision: precision,
            scale: scale,
          ),
          id,
          reason: 'NUMERIC($precision,$scale)',
        );
      }
      expect(jcore.DataTypeRegistry.decodeNumeric(21002), (
        precision: 10,
        scale: 2,
      ));
      expect(jcore.DataTypeRegistry.decodeNumeric(20000), (
        precision: null,
        scale: null,
      ));
      expect(jcore.DataTypeRegistry.isValidNumeric(29999), isTrue);
      expect(jcore.DataTypeRegistry.isValidNumeric(20506), isFalse);
      expect(
        () => jcore.DataTypeRegistry.encodeNumeric(precision: 100),
        throwsArgumentError,
      );
      expect(
        () => jcore.DataTypeRegistry.encodeNumeric(precision: 5, scale: 6),
        throwsArgumentError,
      );
    });

    test('encodes and decodes TEXT lengths', () {
      expect(jcore.DataTypeRegistry.encodeText(), 10000);
      const idsByLength = {1: 10001, 100: 10100, 9999: 19999};
      for (final entry in idsByLength.entries) {
        expect(
          jcore.DataTypeRegistry.encodeText(length: entry.key),
          entry.value,
          reason: 'TEXT(${entry.key})',
        );
      }
      expect(jcore.DataTypeRegistry.decodeText(10100), 100);
      expect(jcore.DataTypeRegistry.decodeText(10000), isNull);
      expect(jcore.DataTypeRegistry.isValidText(19999), isTrue);
      expect(
        () => jcore.DataTypeRegistry.encodeText(length: 10000),
        throwsArgumentError,
      );
    });

    test('validates catalog IDs and maps registered types', () {
      const validity = {
        10000: true,
        21002: true,
        10100: true,
        20001: false,
        80002: false,
      };
      for (final entry in validity.entries) {
        expect(
          jcore.DataTypeRegistry.isValid(entry.key),
          entry.value,
          reason: 'Data type ID ${entry.key}',
        );
      }
      expect(jcore.DataTypeRegistry.contains(7), isTrue);
      expect(jcore.DataTypeRegistry.contains(8), isTrue); // BINARY type added
      expect(
        jcore.DataTypeRegistry.contains(9),
        isFalse,
      ); // Type 9 doesn't exist
      _expectPostgresTypeNames({
        2: 'integer',
        8: 'bytea',
        21002: 'numeric(10,2)',
        10100: 'varchar(100)',
      });
      expect(jcore.parseRegisteredDataTypeId('smallint'), 1);
      expect(jcore.parseRegisteredDataTypeId('int16'), 1);
      expect(
        jcore.parseRegisteredDataTypeId('BINARY'),
        8,
      ); // BINARY type lookup
    });
  });
}

void _testDataTypeMapping() {
  group('getPostgresType', () {
    test('maps base types to PostgreSQL names', () {
      _expectPostgresTypeNames({
        0: 'boolean',
        1: 'smallint',
        2: 'integer',
        3: 'bigint',
        4: 'bigint', // DATETIME
        5: 'bigint', // TIME
        6: 'uuid',
        7: 'jsonb',
        10000: 'text',
        20000: 'numeric',
      });
    });

    test('maps sized NUMERIC to PostgreSQL declarations', () {
      _expectPostgresTypeNames({
        21002: 'numeric(10,2)',
        20100: 'numeric(1,0)',
        29999: 'numeric(99,99)',
        25037: 'numeric(50,37)',
      });
    });

    test('maps sized TEXT to declarations', () {
      _expectPostgresTypeNames({
        10100: 'varchar(100)',
        10001: 'varchar(1)',
        19999: 'varchar(9999)',
      });
    });

    test('returns null for invalid types', () {
      _expectPostgresTypeNames({999999: null, 55555: null, 60025: null});
    });
  });

  group('parseDataTypeId', () {
    test('parses base type names', () {
      _expectParsedTypeIds({
        'integer': 2,
        'int': 2,
        'int2': 1,
        'int4': 2,
        'int8': 3,
        'bigint': 3,
        'boolean': 0,
        'smallint': 1,
        'numeric': 20000,
        'uuid': 6,
        'jsonb': 7,
        'bytea': 8,
        'text': 10000,
        'CUID': null,
      });
    });

    test('is case-insensitive', () {
      _expectParsedTypeIds({'INTEGER': 2, 'Integer': 2, 'BIGINT': 3});
    });

    test('handles whitespace', () {
      _expectParsedTypeIds({' integer ': 2, '\ttext\n': 10000});
    });

    test('returns null for unknown types', () {
      _expectParsedTypeIds({'invalid': null, 'varchar': null, '': null});
    });

    test('returns null for parameterized types', () {
      _expectParsedTypeIds({'numeric(10,2)': null, 'text(100)': null});
    });

    test('round-trip with getPostgresType for base types', () {
      const uniqueTypes = [20000, 0, 2, 6, 7];

      for (final typeId in uniqueTypes) {
        final postgresType = jcore.getPostgresType(typeId);
        expect(postgresType, isNotNull);
        expect(
          jcore.parseDataTypeId(postgresType!),
          typeId,
          reason: 'PostgreSQL type $postgresType for catalog ID $typeId',
        );
      }
    });
  });

  const int32Columns = {'status': 200402, 'version': 200302};
  group('getRequiredDataType', () {
    for (final column in int32Columns.entries) {
      test('returns INT32 for ${column.key} column', () {
        expect(jcore.getRequiredDataType(column.value), 2);
      });
    }

    test('returns null for other column types', () {
      for (final id in [200011, 200004, 200000]) {
        expect(
          jcore.getRequiredDataType(id),
          isNull,
          reason: 'Column type $id',
        );
      }
    });
  });

  group('isValidColumnDataType', () {
    for (final column in int32Columns.entries) {
      test('validates ${column.key} column requires INT32', () {
        expect(jcore.isValidColumnDataType(column.value, 2), isTrue);
        expect(jcore.isValidColumnDataType(column.value, 3), isFalse);
        expect(jcore.isValidColumnDataType(column.value, 20000), isFalse);
      });
    }

    test('validates other columns accept any valid data type', () {
      expect(jcore.isValidColumnDataType(200011, 2), isTrue); // ID + INT32
      expect(jcore.isValidColumnDataType(200011, 3), isTrue); // ID + INT64
      expect(jcore.isValidColumnDataType(200004, 10000), isTrue); // name + TEXT
      expect(
        jcore.isValidColumnDataType(200004, 10100),
        isTrue,
      ); // name + TEXT(100)
    });

    test('rejects invalid data types', () {
      expect(jcore.isValidColumnDataType(200004, 999999), isFalse);
      expect(jcore.isValidColumnDataType(200004, 20025), isFalse);
    });
  });
}

void _expectPostgresTypeNames(Map<int, String?> expected) {
  for (final entry in expected.entries) {
    expect(
      jcore.getPostgresType(entry.key),
      entry.value,
      reason: 'Data type ID ${entry.key}',
    );
  }
}

void _expectParsedTypeIds(Map<String, int?> expected) {
  for (final entry in expected.entries) {
    expect(
      jcore.parseDataTypeId(entry.key),
      entry.value,
      reason: 'Type name "${entry.key}"',
    );
  }
}

void _testNumeric() {
  group('Numeric', () {
    test('preserves exact decimal scale and adds or subtracts exactly', () {
      final price = jcore.Numeric.fromString('12.34', 2);
      final adjustment = jcore.Numeric.fromString('0.6600', 4);
      expect(price.toDisplay(), '12.34');
      expect(jcore.Numeric.fromString('1.239', 2).toDisplay(), '1.23');
      expect((price + adjustment).toDisplay(), '13.0000');
      expect((price - adjustment).toDisplay(), '11.6800');
      expect(
        jcore.Numeric.parse('0.00000000000000000001').toString(),
        '0.00000000000000000001',
      );
    });

    test('multiplies and compares without floating-point rounding', () {
      final left = jcore.Numeric.fromString('12.34', 2);
      final right = jcore.Numeric.fromString('2.5000', 4);
      expect(left.multiplyBy(right).toDisplay(), '30.850000');
      expect((left * 100).toDisplay(), '1234.00');
      expect(jcore.Numeric.parse('1.20'), jcore.Numeric.parse('1.2'));
      expect(
        jcore.Numeric.parse('1.20').hashCode,
        jcore.Numeric.parse('1.2').hashCode,
      );
      expect(jcore.Numeric.parse('-1.2') < jcore.Numeric.parse('0'), isTrue);
      expect(
        jcore.Numeric.parse('2.01') > jcore.Numeric.parse('2.001'),
        isTrue,
      );
    });
  });
}

void _testJxCodec() {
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
}

// Standard TypeX for tests
final _testType = TypeX(
  i: 300007,
  d: 0,
  e: 1,
  a: 1,
  n: 'Integer',
  tgi: 3,
  k: 7,
  c: 'integer',
);

void _testDbContext() {
  group('DbContext', () {
    final context = DbContext.instance;
    final customer = _contextModel(1, 'Customer', 'CUST');
    setUp(context.clear);

    test('activate validates and activates models and fields', () {
      _activateTestModels(
        context,
        [customer],
        fields: [_contextField(1, 1, _testType.i, 'id')],
      );

      expect(context.models.byId(1), customer);
      expect(context.fields.byModel(1), hasLength(1));
      expect(context.fields.byModel(1)[0].c, 'id');
    });

    for (final (description, models) in [
      (
        'activate rejects duplicate model IDs',
        [customer, _contextModel(1, 'Order', 'ORDER')],
      ),
      (
        'activate rejects duplicate model codes',
        [customer, _contextModel(2, 'Order', 'CUST')],
      ),
      ('activate rejects missing model fields', [customer]),
    ]) {
      test(description, () {
        expect(
          () => _activateTestModels(context, models, fields: []),
          throwsArgumentError,
        );
      });
    }

    test('clear removes all registries', () {
      _activateTestModels(context, [customer]);
      context.clear();

      expect(context.models.byId(1), isNull);
      expect(context.fields.byModel(1), isEmpty);
    });
  });

  group('Scoped record operations', () {
    test(
      'failed activation preserves registry handles and live rows',
      () async {
        final context = _activateContext(_TestService.cost('1.00'));
        final models = context.models;
        final fields = context.fields;
        final row = await context.fetchRecord(modelId: 1, recordId: 51);

        expect(
          () => context.activate(
            models: [_testModel, _testModel],
            types: [_testType],
            fields: [],
          ),
          throwsArgumentError,
        );
        expect(models.byId(1), same(_testModel));
        expect(fields.byModel(1).single.c, 'cost');
        expect(context.openForEdit(row, modelId: 1).recordId, 51);

        context.clear();
        expect(models.ids, isEmpty);
        expect(fields.byModel(1), isEmpty);
      },
    );

    test('two contexts isolate rows, drafts, and services', () async {
      final firstService = _TestService.cost('1.00');
      final secondService = _TestService.cost('2.00');
      final first = _activateContext(firstService);
      final second = _activateContext(secondService);

      final row = await first.fetchRecord(modelId: 1, recordId: 51);
      final draft = first.openForEdit(row, modelId: 1);
      expect(draft.recordId, 51);
      expect(() => second.openForEdit(row, modelId: 1), throwsStateError);
      await expectLater(second.saveChanges(draft), throwsStateError);
      expect(secondService.calls, 0);
      expect(
        (await second.fetchRecord(modelId: 1, recordId: 51))
            .fieldByCode('cost', 0),
        '2.00',
      );
    });

    test('accepts equivalent int and BigInt record IDs when editing', () async {
      final context = _activateContext(
        _TestService((_, _) async => _testResult([
          {'i': BigInt.from(51), 'v': 2, 'cost': '1.00'},
        ])),
      );
      final row = await context.fetchRecord(modelId: 1, recordId: 51);
      final draft = context.openForEdit(row, modelId: 1, recordId: 51);
      expect(draft.recordId, 51);
    });

    test(
      'reused point results retain independent context provenance',
      () async {
        final original = _testResult([
          {'i': 51, 'v': 2, 'cost': '1.00'},
        ]);
        const page = Pagination(limit: 3, offset: 1, total: 5);
        final shared = DataModel(
          data: original.data,
          meta: original.meta,
          resultMessage: original.resultMessage,
          pagination: page,
        );
        final service = _SharedResultService(shared, [shared, shared]);
        final first = _activateContext(service);
        final second = _activateContext(service);
        final firstResult = await first.fetchRecord(modelId: 1, recordId: 51);
        final secondResult = await second.fetchRecord(modelId: 1, recordId: 51);
        expect(firstResult, isNot(same(secondResult)));
        expect(firstResult, isNot(same(shared)));
        expect(firstResult.data, shared.data);
        expect(firstResult.meta, shared.meta);
        expect(firstResult.resultMessage, shared.resultMessage);
        expect(firstResult.pagination, same(page));
        expect(first.openForEdit(firstResult, modelId: 1).recordVersion, 2);
        expect(second.openForEdit(secondResult, modelId: 1).recordId, 51);
        expect(
          () => second.openForEdit(firstResult, modelId: 1),
          throwsStateError,
        );
        first.clear();
        expect(
          () => first.openForEdit(firstResult, modelId: 1),
          throwsStateError,
        );
        expect(second.openForEdit(secondResult, modelId: 1).recordId, 51);
      },
    );

    test('rejects a response that completes after scope is cleared', () async {
      final pending = Completer<DataModel>();
      final context = _activateContext(_TestService((_, _) => pending.future));
      final fetch = context.fetchRecord(modelId: 1, recordId: 51);
      final rejected = expectLater(fetch, throwsStateError);
      context.clear();
      context.setQueryService(_TestService.cost('2.00'));
      _activateMetadata(context);
      pending.complete(
        _testResult([
          {'cost': '1.00'},
        ]),
      );
      await rejected;
      expect(
        (await context.fetchRecord(modelId: 1, recordId: 51))
            .fieldByCode('cost', 0),
        '2.00',
      );
    });

    test('rejects a save result after query service changes', () async {
      final pending = Completer<DataModel>();
      final context = _activateContext(
        _TestService((queryId, _) {
          if (queryId == 5000) {
            return Future.value(
              _testResult([
                {'cost': '1.00'},
              ]),
            );
          }
          return pending.future;
        }),
      );
      final row = await context.fetchRecord(modelId: 1, recordId: 51);
      final draft = context.openForEdit(row, modelId: 1);
      final rejected = expectLater(
        context.saveChanges(draft),
        throwsStateError,
      );
      final replacement = _TestService.cost('2.00');
      context.setQueryService(replacement);
      pending.complete(
        _testResult([
          {'cost': '1.00'},
        ]),
      );
      await rejected;
      await expectLater(context.saveChanges(draft), throwsStateError);
      expect(replacement.calls, 0);
    });

    test('decodes by wire code and saves the loaded record version', () async {
      final context = _activateContext(
        _TestService((queryId, params) async {
          if (queryId == 5000) {
            return _testResult([
              {'cost': '9007199254740993.01', 'v': 8},
            ]);
          }
          expect(params, {'i': 51, 'v': 8, 'cost': null});
          return _testResult([
            {'cost': null, 'v': 9},
          ]);
        }),
      );

      final row = await context.fetchRecord(modelId: 1, recordId: 51);
      expect(row.fieldByCode('cost', 0), '9007199254740993.01');
      expect(
        () => context.openForEdit(row, modelId: 1, recordId: 52),
        throwsArgumentError,
      );
      final draft = context.openForEdit(row, modelId: 1);
      draft.setField('cost', null);
      final saved = await context.saveChanges(draft);
      expect(saved.fieldByCode('cost', 0), isNull);
      expect(context.openForEdit(saved, modelId: 1).recordVersion, 9);
    });

    test(
      'rejects standalone drafts that lose the loaded ID or version',
      () async {
        final service = _TestService(
          (_, _) async => _testResult([
            {'cost': '1.00', 'v': 8},
          ]),
        );
        final context = _activateContext(service);
        final row = await context.fetchRecord(modelId: 1, recordId: 51);

        await expectLater(
          context.saveChanges(
            RecordX(
              modelId: 1,
              schemaVersion: 1,
              recordVersion: 8,
              cachedModel: row,
            ),
          ),
          throwsArgumentError,
        );
        await expectLater(
          context.saveChanges(
            RecordX(
              modelId: 1,
              recordId: 51,
              schemaVersion: 1,
              recordVersion: 1,
              cachedModel: row,
            ),
          ),
          throwsArgumentError,
        );
        expect(service.calls, 1);
      },
    );

    test(
      'keeps values from separate queries distinct for the same model',
      () async {
        final service = _TestService(
          (queryId, _) async => _testResult([
            queryId == 1 ? {'cost': '1.00'} : {'name': 'Order'},
          ]),
        );
        final context = _activateContext(service);

        final cost = await context.fetchRecord(
          modelId: 1,
          recordId: 51,
          queryId: 1,
        );
        final name = await context.fetchRecord(
          modelId: 1,
          recordId: 51,
          queryId: 2,
        );
        expect(cost.fieldByCode('cost', 0), '1.00');
        expect(name.fieldByCode('cost', 0), isNull);
        expect(name.fieldByCode('name', 0), 'Order');
      },
    );

    test('binds a new draft and reads its server-assigned identity', () async {
      final service = _TestService((_, params) async {
        expect(params, {'i': 0, 'cost': '3.00'});
        return _testResult([
          {'i': 99, 'cost': '3.00', 'v': 1},
        ]);
      });
      final context = _activateContext(service);
      final staleDraft = context.openForCreate(modelId: 1);
      _activateMetadata(context);
      await expectLater(context.saveChanges(staleDraft), throwsStateError);
      expect(service.calls, 0);

      final draft = context.openForCreate(modelId: 1)..setField('cost', '3.00');
      final row = await context.saveChanges(draft);
      final update = context.openForEdit(row, modelId: 1);
      expect(update.recordId, 99);
      expect(update.recordVersion, 1);
    });
  });

  group('ModelRegistry', () {
    final context = DbContext.instance;
    final customer = _contextModel(123, 'Customer', 'CUST');

    test('byId returns model by ID', () {
      final model = _contextModel(123, 'Test', 'TEST');
      _activateTestModels(context, [model]);

      expect(context.models.byId(123), model);
      expect(context.models.byId(999), isNull);
    });

    test('byName returns model by name', () {
      _activateTestModels(context, [customer]);

      expect(context.models.byName('Customer'), customer);
      expect(context.models.byName('Unknown'), isNull);
    });

    test('byName throws on ambiguous names', () {
      _activateTestModels(context, [
        _contextModel(1, 'Customer', 'CUST1'),
        _contextModel(2, 'Customer', 'CUST2'),
      ]);

      expect(() => context.models.byName('Customer'), throwsArgumentError);
    });

    test('byCode returns model by code', () {
      _activateTestModels(context, [customer]);

      expect(context.models.byCode('CUST'), customer);
      expect(context.models.byCode('UNKNOWN'), isNull);
    });
  });

  group('ModelX composition', () {
    for (final (description, children, hasChildren) in [
      ('hasChildren returns true when mxis is not empty', [10, 20, 30], true),
      ('hasChildren returns false when mxis is empty', <int>[], false),
    ]) {
      test(description, () {
        final invoice = _contextModel(1, 'Invoice', 'INV', children: children);
        expect(invoice.hasChildren, hasChildren);
      });
    }

    for (final (description, type, isComposed) in [
      ('isComposed returns true for mtx 370000', 370000, true),
      ('isComposed returns false for other mtx', 310000, false),
    ]) {
      test(description, () {
        final invoice = _contextModel(1, 'Invoice', 'INV', type: type);
        expect(invoice.isComposed, isComposed);
      });
    }
  });
}

ModelX _contextModel(
  int id,
  String name,
  String code, {
  int editor = 0,
  int type = 300000,
  List<int> children = const [],
}) => ModelX(
  i: id,
  d: 0,
  e: editor,
  a: 1,
  dxi: 1,
  n: name,
  f: 0,
  c: code,
  mtx: type,
  mxis: children,
);

FieldX _contextField(
  int id,
  int modelId,
  int typeId,
  String code, {
  String? name,
}) => FieldX(
  i: id,
  d: 0,
  e: 1,
  a: 1,
  dxi: 1,
  n: name ?? code,
  f: 0,
  mxi: modelId,
  ctx: 0,
  dt: typeId,
  c: code,
);

void _activateTestModels(
  DbContext context,
  List<ModelX> models, {
  List<FieldX>? fields,
}) {
  context.activate(
    models: models,
    types: [_testType],
    fields:
        fields ??
        [
          for (final model in models)
            _contextField(
              model.i,
              model.i,
              _testType.i,
              'cost',
              name: 'Total Cost',
            ),
        ],
  );
}

DbContext _activateContext(IQueryService service) {
  final context = DbContext(queryService: service);
  _activateMetadata(context);
  return context;
}

void _activateMetadata(DbContext context) =>
    _activateTestModels(context, [_testModel]);

final _testModel = _contextModel(1, 'Order', 'order');

class _SharedResultService implements IQueryService {
  _SharedResultService(this.result, this.groups);
  final DataModel result;
  final List<DataModel> groups;

  @override
  Future<DataModel> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async => result;

  @override
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async => groups;

  @override
  Future<({DataModel model, Pagination? pagination})> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async => (model: result, pagination: result.pagination);
}

class _TestService implements IQueryService {
  _TestService(this.respond);

  _TestService.cost(String cost)
    : this(
        (_, _) async => _testResult([
          {'cost': cost},
        ]),
      );

  _TestService.empty({int modelId = 1})
    : this((_, _) async => _testResult([], modelId: modelId));

  final Future<DataModel> Function(int, Map<String, dynamic>) respond;
  int calls = 0;

  @override
  Future<DataModel> executeQuery(int queryId, Map<String, dynamic> params) {
    calls++;
    return respond(queryId, params);
  }

  @override
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    // Stub implementation for tests
    throw UnimplementedError('executeComposedQuery not implemented in test');
  }

  @override
  Future<({DataModel model, Pagination? pagination})> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    // Stub implementation for tests
    throw UnimplementedError('executePagedQuery not implemented in test');
  }
}

void _testDbContextQueryX() {
  group('DbContext QueryX', () {
    test('activate registers queries and parameters', () {
      final context = _context(
        queries: [_getModelX, _setModelX],
        params: [
          _param('dxi', name: 'Domain ID', required: true),
          _param('limit', id: 2, name: 'Limit'),
        ],
      );

      expect(context.queries.byId(207)?.c, 'getmodelx');
      expect(context.queries.byCode('setmodelx')?.i, 208);
      expect(context.params.byQuery(207), hasLength(2));
      expect(context.params.byCode(207, 'dxi')?.req, isTrue);
      expect(context.params.byCode(207, 'limit')?.req, isFalse);
    });

    test('activate rejects a parameter whose query is missing', () {
      expect(
        () => _context(queries: [], params: [_param('test', queryId: 999)]),
        throwsArgumentError,
      );
    });

    void rejectsQuery(
      String description, {
      QueryX? query,
      List<ParamX> params = const [],
      Map<String, dynamic> op = const {},
      Object data = const [],
    }) {
      test(description, () async {
        final operation = query ?? _getModelX;
        final context = _context(
          service: _TestService.empty(),
          queries: [operation],
          params: params,
        );

        await expectLater(
          context.executeQuery(
            queryId: operation.i,
            op: op,
            data: data,
            cache: false,
          ),
          throwsArgumentError,
        );
      });
    }

    rejectsQuery(
      'executeQuery validates unknown parameters',
      params: [_param('valid')],
      op: {'unknown': 123},
    );
    rejectsQuery(
      'executeQuery validates required parameters',
      params: [_param('required', required: true)],
    );
    rejectsQuery(
      'executeQuery validates request shape for GET',
      data: {'invalid': 'map'},
    );
    rejectsQuery(
      'executeQuery validates request shape for single SET',
      query: _query(208, 'setmodelx', qtx: 520001, isSingle: true),
      data: [
        {'i': 1},
        {'i': 2},
      ],
    );

    test('getModelListQuery finds designated query', () {
      final context = _context(
        queries: [
          _query(207, 'getmodelx', role: 'model_output'),
          _getSingleModelX,
        ],
      );

      final listQuery = context.getModelListQuery(104);
      expect(listQuery.i, 207);
      expect(listQuery.role, 'model_output');
    });

    test('getModelListQuery falls back to GET non-single', () {
      final context = _context(queries: [_getModelX, _getSingleModelX]);

      final listQuery = context.getModelListQuery(104);
      expect(listQuery.i, 207);
      expect(listQuery.isSingle, isFalse);
    });

    test('getModelListQuery throws if no list query found', () {
      final context = _context(queries: [_setModelX]);

      expect(() => context.getModelListQuery(104), throwsStateError);
    });

    test('bindModel delivers current cached models immediately', () async {
      final context = _context(service: _TestService.empty(modelId: 104));
      context.bindModel(modelId: 104, uiId: 'initial-ui', callback: (_, _) {});
      await context.executeQuery(queryId: 207);

      DataModel? receivedModel;
      int? receivedRevision;
      context.bindModel(
        modelId: 104,
        uiId: 'test-ui-1',
        callback: (table, revision) {
          receivedModel = table;
          receivedRevision = revision;
        },
      );

      expect(receivedModel, isNotNull);
      expect(receivedRevision, greaterThan(0));
    });

    test('cache refreshes notify only the current model bindings', () async {
      final context = _context(service: _TestService.empty(modelId: 104));
      var firstCalls = 0;
      var secondCalls = 0;
      context.bindModel(
        modelId: 104,
        uiId: 'ui-1',
        callback: (table, revision) => firstCalls++,
      );
      context.bindModel(
        modelId: 104,
        uiId: 'ui-2',
        callback: (table, revision) => secondCalls++,
      );

      await context.executeQuery(queryId: 207);
      expect((firstCalls, secondCalls), (1, 1), reason: 'first refresh');
      await context.executeQuery(queryId: 207);
      expect((firstCalls, secondCalls), (2, 2), reason: 'repeated refresh');

      context.unbindModel(modelId: 104, uiId: 'ui-1');
      await context.executeQuery(queryId: 207);
      expect((firstCalls, secondCalls), (2, 3), reason: 'one listener remains');

      context.unbindModel(modelId: 104, uiId: 'ui-2');
      await context.executeQuery(queryId: 207);
      expect((firstCalls, secondCalls), (2, 3), reason: 'no listeners remain');
      expect(context.getCachedModel(104), isNull);
    });

    test('executeQuery deduplicates concurrent requests', () async {
      final response = Completer<DataModel>();
      final service = _TestService((_, _) => response.future);
      final context = _context(service: service);

      final first = context.executeQuery(queryId: 207);
      final second = context.executeQuery(queryId: 207);
      response.complete(_testResult([]));

      final result = await first;
      expect(result.data, isEmpty);
      expect(await second, same(result));
      expect(service.calls, 1);
    });

    test(
      'executeQuery allows different models to refresh concurrently',
      () async {
        final response = Completer<DataModel>();
        final service = _TestService((_, _) => response.future);
        final context = _context(
          service: service,
          models: [_modelX, _fieldX],
          fields: [..._testFields, _fieldXId],
          queries: [_getModelX, _query(208, 'getmodelx2', modelId: 105)],
        );

        final first = context.executeQuery(queryId: 207);
        final second = context.executeQuery(queryId: 208);
        final callsBeforeRelease = service.calls;
        response.complete(_testResult([]));
        await first;
        await second;

        expect(callsBeforeRelease, 2);
        expect(service.calls, 2);
      },
    );
  });
}

DbContext _context({
  IQueryService? service,
  List<ModelX>? models,
  List<FieldX>? fields,
  List<QueryX>? queries,
  List<ParamX> params = const [],
}) => DbContext(queryService: service)
  ..activate(
    models: models ?? [_modelX],
    types: _testTypes,
    fields: fields ?? _testFields,
    queries: queries ?? [_getModelX],
    params: params,
  );

final _modelX = _contextModel(104, 'ModelX', 'modelx', editor: 1, type: 300004);
final _fieldX = _contextModel(105, 'FieldX', 'fieldx', editor: 1, type: 300004);

const _testTypes = [
  TypeX(
    i: 300001,
    d: 0,
    e: 1,
    a: 1,
    n: 'SMALLINT',
    tgi: 3,
    k: 1,
    c: 'smallint',
  ),
  TypeX(i: 300002, d: 0, e: 1, a: 1, n: 'INT', tgi: 3, k: 2, c: 'int'),
  TypeX(i: 300003, d: 0, e: 1, a: 1, n: 'INT64', tgi: 3, k: 3, c: 'int64'),
  TypeX(i: 300010, d: 0, e: 1, a: 1, n: 'TEXT', tgi: 3, k: 10, c: 'text'),
];

final _testFields = [
  _contextField(400001, 104, 300003, 'i', name: 'id'),
  _contextField(400006, 104, 300010, 'n', name: 'name'),
];
final _fieldXId = _contextField(400007, 105, 300003, 'i', name: 'id');

final _getModelX = _query(207, 'getmodelx');
final _setModelX = _query(208, 'setmodelx', qtx: 520001);
final _getSingleModelX = _query(209, 'getmodelxsingle', isSingle: true);

QueryX _query(
  int id,
  String code, {
  int modelId = 104,
  int qtx = 520000,
  bool isSingle = false,
  String? role,
}) => QueryX(
  i: id,
  d: 0,
  e: 1,
  a: 1,
  dxi: 1,
  n: code,
  f: 0,
  c: code,
  modelId: modelId,
  qtx: qtx,
  isSingle: isSingle,
  role: role,
);

ParamX _param(
  String code, {
  int id = 1,
  int queryId = 207,
  String? name,
  bool required = false,
}) => ParamX(
  i: id,
  d: 0,
  e: 1,
  a: 1,
  dxi: 1,
  f: 0,
  qxi: queryId,
  n: name ?? code,
  c: code,
  dt: 2,
  req: required,
);

/// Creates a DataModel with positional rows from field-code maps.
///
/// This helper converts map-based test data to the positional row format
/// that DataModel expects internally. For tests, this simulates what
/// decodeResponse does with HTTP JSON.
DataModel _testResult(List<Map<String, dynamic>> rows, {int modelId = 1}) {
  if (rows.isEmpty) {
    // Empty result with minimal metadata
    return DataModel(
      data: [],
      meta: [
        Metadata(i: modelId, c: 'test', n: 'Test', t: 310000, p: 0, dt: 0),
      ],
    );
  }

  // Extract field codes from first row to build metadata
  final fieldCodes = rows.first.keys.toList();
  final descriptors = <Metadata>[
    // ModelX descriptor
    Metadata(i: modelId, c: 'test', n: 'Test', t: 310000, p: 0, dt: 0),
    // FieldX descriptors for each field
    ...fieldCodes.asMap().entries.map((entry) {
      final index = entry.key;
      final code = entry.value;
      // Determine data type based on value
      int dataType = 10000; // TEXT default
      final value = rows.first[code];
      if (value is int) {
        dataType = 2; // INT32
      } else if (value is BigInt) {
        dataType = 3; // INT64
      } else if (value is Numeric) {
        dataType = 20000; // NUMERIC
      } else if (value is bool) {
        dataType = 0; // BOOLEAN
      }

      return Metadata(
        i: 400000 + index + 1,
        c: code,
        n: code,
        t: 400000, // FieldX type
        p: modelId, // parent model
        dt: dataType,
      );
    }),
  ];

  // Convert map rows to positional rows using descriptor order
  final positionalRows = <List<dynamic>>[];
  for (final row in rows) {
    final positionalRow = <dynamic>[];
    for (final field in descriptors.skip(1)) {
      positionalRow.add(row[field.c]);
    }
    positionalRows.add(positionalRow);
  }

  return DataModel(data: positionalRows, meta: descriptors);
}

void _testDbContextModels() {
  test('disposing a Surface releases its shared model subscription', () async {
    final service = _TestService(
      (_, _) async => _testResult([
        {'i': 42},
      ], modelId: 104),
    );
    final context = _context(service: service);
    ComposedViewModel surface(String instanceId) => _juxViewModel(service)
      ..bindModelCache(
        context: context,
        modelId: 104,
        uxId: 'modelx-records',
        instanceId: instanceId,
        dataSource: 'records',
      );
    final first = surface('first');
    final second = surface('second');

    await first.load(listOperationId: 207);
    expect(second.model, same(first.model));
    expect(context.modelConsumers(104), hasLength(2));
    first.dispose();
    expect(context.getCachedModel(104), same(second.model));
    expect(context.modelConsumers(104).single.instanceId, 'second');
    second.dispose();
    expect(context.modelConsumers(104), isEmpty);
    expect(context.getModelSnapshot(104), isNull);
  });

  test('caches query results and notifies bindings', () async {
    const invoiceId = '9007199254740993';
    final service = _TestService((queryId, params) async {
      expect(queryId, 207);
      expect(params, {'data': []});
      return DataModel.decodeResponse(
        body:
            '''
          {
            "data": [[{"i": $invoiceId}]],
            "meta": [
              [
                {"i":104,"c":"invoice","n":"Invoice","t":370000,"p":0,"dt":0},
                {"i":1,"c":"i","n":"ID","t":400000,"p":104,"dt":3}
              ]
            ],
            "result": {"message": "successfull"}
          }
        ''',
      );
    });
    final db = _context(service: service);
    DataModel? published;
    db.bindModel(
      modelId: 104,
      uiId: 'invoice-ui',
      callback: (model, _) => published = model,
    );
    final result = await db.fetchModelList(modelId: 104);

    expect(db.getCachedModel(104), same(result));
    expect(published, same(result));
    expect(result.data, hasLength(1));
    expect(result.fieldById(1, 0), BigInt.parse(invoiceId));
  });

  test(
    'point and filtered reads or writes do not replace the cached collection',
    () async {
      final db = _context(
        service: _TestService(
          (queryId, params) async => _testResult([
            {'i': params.containsKey('op') ? 42 : queryId},
          ], modelId: 104),
        ),
        queries: [_getModelX, _getSingleModelX, _setModelX],
        params: [_param('i')],
      );
      db.bindModel(modelId: 104, uiId: 'collection', callback: (_, _) {});
      final collection = await db.fetchModelList(modelId: 104);
      final point = await db.executeQuery(queryId: 209);
      final filtered = await db.executeQuery(queryId: 207, op: {'i': 42});
      final saved = await db.executeQuery(queryId: 208, data: {'i': 208});

      expect(point.fieldByCode('i', 0), 209);
      expect(filtered.fieldByCode('i', 0), 42);
      expect(saved.fieldByCode('i', 0), 208);
      expect(db.getCachedModel(104), same(collection));
    },
  );

  test(
    'rejects an old refresh without removing the new in-flight request',
    () async {
      final oldResponse = Completer<DataModel>();
      final newResponse = Completer<DataModel>();
      final db = _context(service: _TestService((_, _) => oldResponse.future));
      db.bindModel(modelId: 104, uiId: 'collection', callback: (_, _) {});
      final pending = db.executeQuery(queryId: 207);
      final rejected = expectLater(pending, throwsStateError);

      final newService = _TestService((_, _) => newResponse.future);
      db.setQueryService(newService);
      final current = db.executeQuery(queryId: 207);
      oldResponse.complete(_testResult([], modelId: 104));
      await rejected;
      final duplicate = db.executeQuery(queryId: 207);
      newResponse.complete(
        _testResult([
          {'i': 42},
        ], modelId: 104),
      );

      final published = await current;
      expect(await duplicate, same(published));
      expect(db.getCachedModel(104), same(published));
      expect(newService.calls, 1);
    },
  );

  test('session isolation - separate DbContext instances have isolated caches',
      () async {
    final service = _TestService(
      (_, _) async => _testResult([
        {'i': 42},
      ], modelId: 104),
    );

    // Create two separate DbContext instances
    final db1 = _context(service: service);
    final db2 = _context(service: service);

    // Bind and load in first context
    db1.bindModel(modelId: 104, uiId: 'ui-1', callback: (_, _) {});
    final model1 = await db1.executeQuery(queryId: 207);

    // Verify first context has cached model
    expect(db1.getCachedModel(104), same(model1));

    // Verify second context does NOT have cached model
    expect(db2.getCachedModel(104), isNull);

    // Load in second context
    db2.bindModel(modelId: 104, uiId: 'ui-2', callback: (_, _) {});
    final model2 = await db2.executeQuery(queryId: 207);

    // Verify each context has its own cache entry
    expect(db1.getCachedModel(104), same(model1));
    expect(db2.getCachedModel(104), same(model2));
    expect(db1.getCachedModel(104), isNot(same(model2)));
  });

  test('failed refresh preserves cache state and does not corrupt cache',
      () async {
    var shouldFail = false;
    final service = _TestService((_, _) async {
      if (shouldFail) throw Exception('Network error');
      return _testResult([
        {'i': 42},
      ], modelId: 104);
    });

    final db = _context(service: service);
    db.bindModel(modelId: 104, uiId: 'test-ui', callback: (_, _) {});

    // Initial successful load
    final initial = await db.executeQuery(queryId: 207);
    expect(db.getCachedModel(104), same(initial));

    // Fail the next refresh
    shouldFail = true;

    // Refresh should fail but preserve cache
    await expectLater(db.executeQuery(queryId: 207), throwsException);

    // Cache should still have the initial snapshot
    expect(db.getCachedModel(104), same(initial));

    // Subsequent successful refresh should update cache
    shouldFail = false;
    final refreshed = await db.executeQuery(queryId: 207);
    expect(db.getCachedModel(104), same(refreshed));
    expect(db.getCachedModel(104), isNot(same(initial)));
  });

  test('write invalidation marks cache stale and notifies subscribers',
      () async {
    final service = _TestService((queryId, _) async {
      return _testResult([
        {'i': queryId == 207 ? 42 : 99},
      ], modelId: 104);
    });

    final db = _context(
      service: service,
      queries: [_getModelX, _setModelX],
    );

    // Register write query with invalidation
    db.registerModelQueries([
      ModelQueryBinding(
        queryId: 208,
        modelId: 104,
        invalidatesModelIds: {104},
      ),
    ]);

    ModelCacheSnapshot? notifiedSnapshot;
    final subscription = db.subscribeModel(
      modelId: 104,
      uxId: 'test-ui',
      instanceId: 'instance-1',
      dataSource: 'records',
      onChanged: (snapshot) {
        notifiedSnapshot = snapshot;
      },
    );

    // Initial load
    await db.executeQuery(queryId: 207);
    expect(notifiedSnapshot?.isStale, isFalse);

    // Execute write and mark written
    await db.executeQuery(queryId: 208, data: {'i': 42, 'name': 'Updated'});
    db.markQueryWritten(208);

    // Cache should be marked stale
    expect(notifiedSnapshot?.isStale, isTrue);

    // Refresh should clear stale flag
    await db.executeQuery(queryId: 207);
    expect(notifiedSnapshot?.isStale, isFalse);

    subscription.close();
  });

  test('sparse updates distinguish null from omitted fields', () {
    final original = _testResult([
      {'i': 1, 'name': 'Original', 'notes': 'Some notes', 'status': 1},
    ]);

    final record = RecordX(
      modelId: 104,
      recordId: 1,
      schemaVersion: 1,
      recordVersion: 1,
      cachedModel: original,
    );

    // Set one field to null explicitly
    record.setField('notes', null);

    // Set another field to a value
    record.setField('name', 'Updated');

    // Do NOT touch 'status' field

    final payload = record.toJson();

    // Payload should include explicit null
    expect(payload['notes'], isNull);
    expect(payload.containsKey('notes'), isTrue);

    // Payload should include changed field
    expect(payload['name'], 'Updated');

    // Payload should NOT include unchanged field
    expect(payload.containsKey('status'), isFalse);

    // Verify required fields are present
    expect(payload.keys, containsAll(['i', 'v', 'notes', 'name']));
    expect(payload.keys, isNot(contains('status')));
  });

  test('preserves exact BigInt and Numeric values across transport', () {
    // Large int64 that exceeds JS safe integer range
    const largeId = '9007199254740993'; // 2^53 + 1
    final bigIntValue = BigInt.parse(largeId);

    // Create model with BigInt and Numeric
    final model = DataModel.decodeResponse(
      body: '''
        {
          "data": [[{"i": $largeId, "amount": 12345.67}]],
          "meta": [
            [
              {"i":104,"c":"invoice","n":"Invoice","t":370000,"p":0,"dt":0},
              {"i":1,"c":"i","n":"ID","t":400000,"p":104,"dt":3},
              {"i":2,"c":"amount","n":"Amount","t":400000,"p":104,"dt":20000}
            ]
          ],
          "result": {"message": "successfull"}
        }
      ''',
    );

    // Verify BigInt preservation
    expect(model.fieldByCode('i', 0), bigIntValue);
    expect(model.fieldByCode('i', 0).toString(), largeId);

    // Verify Numeric preservation
    final amount = model.fieldByCode('amount', 0) as Numeric;
    expect(amount.toString(), '12345.67');
    expect(amount.toNum(), 12345.67);

    // Verify exact equality (not approximate)
    expect(model.fieldByCode('i', 0), equals(BigInt.parse('9007199254740993')));
    expect(amount, equals(Numeric.parse('12345.67')));
  });
}

void _testRecordX() {
  group('RecordX basic operations', () {
    test('reverted values clear field edits without losing explicit nulls', () {
      final record = _recordDraft(
        cachedModel: _testResult([
          {
            'name': 'Original',
            'notes': null,
            'details': {
              'items': [1, 2],
            },
          },
        ]),
      );
      record.setField('name', 'Original');
      record.setField('notes', null);
      record.setField('details', {
        'items': [1, 2],
      });
      expect(record.isDirty, isFalse);
      record.setField('name', 'Changed');
      record.setField('new_field', null);
      record.setField('name', 'Original');
      expect(record.toJson(), {'i': 1, 'new_field': null});
      expect(record.isDirty, isTrue);
    });

    test(
      'reverting a section clears its change while retaining field edits',
      () {
        final record = _invoiceDraft();
        record.setField('note', 'Keep');
        record.setSectionRow('invoiceDetails', 0, {
          'line_id': 1,
          'product_name': 'Changed',
        });
        record.setSectionRow('invoiceDetails', 0, {
          'line_id': 1,
          'product_name': 'Widget Pro',
        });
        expect(record.toJson(), {'i': 1, 'note': 'Keep'});
        record.reset();
        expect(record.isDirty, isFalse);
      },
    );
    test('creates editable record with model ID and record ID', () {
      final record = _recordDraft();

      expect(record.modelId, equals(500));
      expect(record.recordId, equals(1));
      expect(record.schemaVersion, equals(1));
      expect(record.isDirty, isFalse);
    });

    test('tracks field edits', () {
      final record = _recordDraft();

      record.setField('customer_name', 'New Customer');

      expect(record.isDirty, isTrue);
      expect(record.getField('customer_name'), equals('New Customer'));
    });

    test('exports to JSON with edited fields only', () {
      final record = _recordDraft(schemaVersion: 5, recordVersion: 9);

      record.setField('customer_name', 'New Customer');
      record.setField('total_amount', '5000.00');

      expect(record.toJson(), {
        'i': 1,
        'v': 9,
        'customer_name': 'New Customer',
        'total_amount': '5000.00',
      });
    });

    test('reset clears all edits', () {
      final record = _recordDraft();

      record.setField('customer_name', 'New Customer');
      expect(record.isDirty, isTrue);

      record.reset();

      expect(record.isDirty, isFalse);
      expect(record.toJson(), {'i': 1});
    });

    test('uses wire codes for edits and preserves explicit nulls', () {
      final record = _recordDraft(
        cachedModel: _testResult([const {'notes': 'Stored value'}]),
      );

      expect(record.getField('notes'), 'Stored value');
      expect(record.toJson(), {'i': 1});

      record.setField('notes', null);
      expect(record.getField('notes'), isNull);
      expect(record.toJson(), {'i': 1, 'notes': null});
    });

    test('protects record ID, version, and section removal keys', () {
      final record = _recordDraft(
        recordVersion: 3,
        cachedModel: _testResult([const {'v': 3}]),
      );

      for (final key in ['i', 'v', '_removed_items']) {
        expect(() => record.setField(key, 0), throwsArgumentError);
        expect(() => record.setSectionRows(key, []), throwsArgumentError);
        expect(() => record.addSectionRow(key, {}), throwsArgumentError);
        expect(() => record.removeSectionRow(key, 0), throwsArgumentError);
      }
      expect(record.isDirty, isFalse);
      expect(record.toJson(), {'i': 1, 'v': 3});
    });
  });

  group('RecordX section operations', () {
    test('an explicitly empty unprojected section remains a change', () {
      final record = _recordDraft();
      record.setSectionRows('items', []);
      expect(record.isDirty, isTrue);
      expect(record.toJson(), {'i': 1, 'items': []});
    });

    test('tracks section row edits', () {
      final record = _invoiceDraft();

      record.setSectionRow('invoiceDetails', 0, {
        'line_id': 1,
        'product_name': 'Updated Widget',
        'quantity': 20,
        'unit_price': '80.00',
        'line_total': '1600.00',
      });

      expect(record.isDirty, isTrue);

      final details = record.getSectionRows('invoiceDetails');
      expect(details[0]['product_name'], equals('Updated Widget'));
      expect(details[0]['quantity'], equals(20));
    });

    test('adds new section row', () {
      final record = _invoiceDraft();

      record.addSectionRow('invoiceDetails', {
        'line_id': 3,
        'product_name': 'New Product',
        'quantity': 7,
        'unit_price': '50.00',
        'line_total': '350.00',
      });

      final details = record.getSectionRows('invoiceDetails');
      expect(details.length, equals(3));
      expect(details[2]['product_name'], equals('New Product'));
    });

    test('removes section row', () {
      final record = _invoiceDraft();
      record.removeSectionRow('invoiceDetails', 1);

      expect(record.getSectionRows('invoiceDetails'), [
        containsPair('product_name', 'Widget Pro'),
      ]);
      expect(record.toJson()['_removed_invoiceDetails'], [2]);
    });

    test('remove first row then edit remaining row targets correct row', () {
      final record = _invoiceDraft();
      const editedRow = {
        'line_id': 2,
        'product_name': 'Edited Gadget',
        'quantity': 10,
        'unit_price': '200.00',
        'line_total': '2000.00',
      };
      record.removeSectionRow('invoiceDetails', 0);
      record.setSectionRow('invoiceDetails', 0, editedRow);

      expect(record.toJson(), {
        'i': 1,
        'invoiceDetails': [editedRow],
        '_removed_invoiceDetails': [1],
      });
    });

    test('replaces entire section', () {
      final record = _invoiceDraft();
      record.setSectionRows('invoiceDetails', [
        {
          'line_id': 10,
          'product_name': 'Replacement Item',
          'quantity': 1,
          'unit_price': '1000.00',
          'line_total': '1000.00',
        },
      ]);

      expect(record.getSectionRows('invoiceDetails'), [
        containsPair('product_name', 'Replacement Item'),
      ]);
    });

    test('edits and removes unsaved rows without sending removal IDs', () {
      final record = RecordX(modelId: 500, schemaVersion: 1);

      record.addSectionRow('items', {'name': 'Missing ID'});
      record.addSectionRow('items', {'i': 0, 'name': 'First'});
      record.addSectionRow('items', {'i': 0, 'name': 'Second'});
      record.addSectionRow('items', {'id': 42, 'name': 'Proposed ID'});
      record.setSectionRow('items', 0, {'name': 'Updated missing ID'});
      record.setSectionRow('items', 2, {'name': 'Updated second'});

      expect(record.getSectionRows('items'), [
        {'name': 'Updated missing ID'},
        {'i': 0, 'name': 'First'},
        {'i': 0, 'name': 'Updated second'},
        {'id': 42, 'name': 'Proposed ID'},
      ]);

      record.removeSectionRow('items', 0);
      record.removeSectionRow('items', 0);
      record.removeSectionRowById('items', 42);
      expect(record.toJson(), {
        'i': 0,
        'items': [
          {'i': 0, 'name': 'Updated second'},
        ],
      });
    });

    test('preserves missing fields, explicit nulls and BigInt section IDs', () {
      final id = BigInt.parse('9007199254740993');
      final model = _testResult([
        {'i': id, 'a': null, 'b': null},
        {'i': BigInt.from(2), 'a': null, 'b': 'kept'},
      ]);
      final draft = RecordX(
        modelId: 1,
        schemaVersion: 1,
        cachedSections: {'items': model},
        sectionFieldsPresent: {
          'items': [
            {'i', 'a'},
            {'i', 'b'},
          ],
        },
      );
      expect(draft.getSectionRows('items'), [
        {'i': id, 'a': null},
        {'i': BigInt.from(2), 'b': 'kept'},
      ]);
      draft.removeSectionRowById('items', id);
      expect(draft.toJson(), {
        'i': 0,
        'items': [
          {'i': BigInt.from(2), 'b': 'kept'},
        ],
        '_removed_items': [id],
      });
    });

    test('uses declared section ID codes for updates and removals', () {
      final record = RecordX(
        modelId: 500,
        schemaVersion: 1,
        sectionIdentityCodes: {'items': 'item_key'},
      );
      record.setSectionRows('items', [
        {'item_key': '9007199254740993', 'i': 7, 'name': 'First'},
        {
          'item_key': 'c9ccfd13-1a26-48f9-8c63-fd62a89dc44a',
          'i': 7,
          'name': 'Second',
        },
      ]);

      record.setSectionRowById('items', '9007199254740993', {
        'name': 'Updated',
      });
      record.removeSectionRowById(
        'items',
        'c9ccfd13-1a26-48f9-8c63-fd62a89dc44a',
      );

      expect(record.toJson(), {
        'i': 0,
        'items': [
          {'item_key': '9007199254740993', 'name': 'Updated'},
        ],
        '_removed_items': ['c9ccfd13-1a26-48f9-8c63-fd62a89dc44a'],
      });
    });
  });
}

RecordX _recordDraft({
  int schemaVersion = 1,
  int? recordVersion,
  DataModel? cachedModel,
}) => RecordX(
  modelId: 500,
  recordId: 1,
  schemaVersion: schemaVersion,
  recordVersion: recordVersion,
  cachedModel: cachedModel,
);

RecordX _invoiceDraft() => RecordX(
  modelId: 500,
  recordId: 1,
  schemaVersion: 1,
  cachedSections: {
    'invoiceDetails': DataModel(
      data: [
        [1, 'Widget Pro'],
        [2, 'Gadget Deluxe'],
      ],
      meta: [
        Metadata(i: 500, c: 'invoice_detail', n: 'Invoice Detail', t: 300000, p: 0, dt: 0),
        Metadata(i: 5001, c: 'line_id', n: 'Line ID', t: 400000, p: 500, dt: 3),
        Metadata(i: 5002, c: 'product_name', n: 'Product Name', t: 400000, p: 500, dt: 10000),
      ],
    ),
  },
  sectionIdentityCodes: const {'invoiceDetails': 'line_id'},
);

void _testMetaX() {
  group('DomainX', () {
    for (final (name, id, parent, type, isRoot) in [
      ('framework', -500, -1, DomainType.framework, false),
      ('template', -1001, -1001, DomainType.template, true),
      ('solution', 1, 1, DomainType.solution, true),
    ]) {
      test('type detection - $name', () {
        final domain = _domainWithIdentity(id, parent);
        expect(domain.type, type);
        expect(domain.isRoot, isRoot);
      });
    }

    test('isRoot check', () {
      expect(_domainWithIdentity(-1, -1).isRoot, isTrue);
      expect(_domainWithIdentity(100, 1).isRoot, isFalse);
    });

    test('JSON serialization', () {
      final domain = DomainX(
        i: 1,
        d: 1700000000000,
        e: 1,
        a: 1,
        n: 'Test',
        c: 'test',
        p: -1,
        iDxis: [1, 2, 3],
        cDxis: [4, 5, 6],
        sc: 3,
        tc: 3,
        ry: -1,
        cc: 3,
      );

      final json = domain.toJson();
      final decoded = DomainX.fromJson(json);

      expect(decoded.i, domain.i);
      expect(decoded.n, domain.n);
      expect(decoded.c, domain.c);
      expect(decoded.type, domain.type);
    });

    test('max calculations', () {
      final domain = DomainX(
        i: 1,
        d: 1700000000000,
        e: 1,
        a: 1,
        n: 'Test',
        c: 'test',
        p: 1,
        sc: 3,
        tc: 2,
        cc: 4,
      );

      expect(domain.maxServers, 999); // 10^3 - 1
      expect(domain.maxTerminals, 99); // 10^2 - 1
      expect(domain.maxSerialPerMs, 9999); // 10^4 - 1
    });
  });

  group('TableX', () {
    test('table type decoding', () {
      final table = TableX(
        i: 1,
        d: 1700000000000,
        e: 1,
        a: 1,
        dxi: 1,
        n: 'Test Table',
        f: 0,
        ttx: 100040, // Private, Auto-increment BIGINT, Flat with log off
        c: 'test_table',
      );

      final decoded = table.tableType;
      expect(decoded.sync, 0); // Private
      expect(decoded.logging, 0); // Off
      expect(decoded.recursion, 0); // Flat
      expect(decoded.algorithm, 1); // Auto Increment
      expect(decoded.format, 4); // BIGINT
    });

    test('unique foreign-parent serialization', () {
      final table = TableX(
        i: 1,
        d: 1700000000000,
        e: 1,
        a: 1,
        dxi: 1,
        n: 'Table',
        f: 0,
        c: 'table',
        fp: 100,
      );

      final decoded = TableX.fromJson(table.toJson());
      expect(decoded.fp, 100);
      expect(decoded.toJson()['fp'], 100);
    });
  });
}

DomainX _domainWithIdentity(int id, int parent) => DomainX(
  i: id,
  d: 1700000000000,
  e: 1,
  a: 1,
  n: 'Test',
  c: 'test',
  p: parent,
);

void _testJuxCatalog() {
  group('UIG/UIX Catalog', () {
    test('catalog has no duplicate IDs or codes', () {
      final errors = validateCatalog();
      expect(errors, isEmpty, reason: errors.join('; '));
    });

    test('all UIX types are within their group ranges', () {
      expect(UIX.deskWorkspace.validateRange(), isTrue);
      expect(UIX.mobileWorkspace.validateRange(), isTrue);
      expect(UIX.recordSurface.validateRange(), isTrue);
      expect(UIX.collectionPanel.validateRange(), isTrue);
      expect(UIX.inspectionPanel.validateRange(), isTrue);
      expect(UIX.formPanel.validateRange(), isTrue);
    });

    test('can lookup UIX by ID', () {
      expect(UIX.byId(1), UIX.deskWorkspace);
      expect(UIX.byId(1000), UIX.recordSurface);
      expect(UIX.byId(10000), UIX.collectionPanel);
      expect(UIX.byId(999999), isNull);
    });

    test('can lookup UIX by code', () {
      expect(UIX.byCode('desk_workspace'), UIX.deskWorkspace);
      expect(UIX.byCode('collection_panel'), UIX.collectionPanel);
      expect(UIX.byCode('unknown'), isNull);
    });

    test('can lookup UIG by ID', () {
      expect(UIG.byId(1), UIG.workspace);
      expect(UIG.byId(4), UIG.panel);
      expect(UIG.byId(99), isNull);
    });

    test('UIG range membership works correctly', () {
      expect(UIG.workspace.contains(1), isTrue);
      expect(UIG.workspace.contains(99), isTrue);
      expect(UIG.workspace.contains(100), isFalse);
      expect(UIG.panel.contains(10000), isTrue);
      expect(UIG.panel.contains(99999), isTrue);
      expect(UIG.panel.contains(100000), isFalse);
    });
  });

  group('WorkspaceDef', () {
    const workspaceJson = {
      'key': 'main_workspace',
      'schemaVersion': 1,
      'uix': 1,
      'title': 'Main Workspace',
      'destinations': [
        {'id': 'home', 'label': 'Home', 'viewKey': 'home_view'},
        {'id': 'data', 'label': 'Data', 'viewKey': 'data_view'},
      ],
      'initialDestination': 'home',
    };

    test('parses valid workspace definition', () {
      final workspace = WorkspaceDef.fromJson(workspaceJson);
      expect(workspace.key, 'main_workspace');
      expect(workspace.uix, UIX.deskWorkspace);
      expect(workspace.destinations, hasLength(2));
      expect(workspace.initialDestination, 'home');
      expect(workspace.validate(), isEmpty);
    });

    test('rejects workspace with wrong UIX type', () {
      final workspace = WorkspaceDef.fromJson({...workspaceJson, 'uix': 10000});
      _expectFirstJuxError(workspace.validate(), 'not a workspace type');
    });

    test('rejects workspace with missing initial destination', () {
      final workspace = WorkspaceDef.fromJson({
        ...workspaceJson,
        'initialDestination': 'missing',
      });
      _expectFirstJuxError(workspace.validate(), 'not found');
    });
  });

  group('SurfaceDef', () {
    const surfaceJson = {
      'key': 'record_view',
      'schemaVersion': 1,
      'uix': 1000,
      'title': 'Record View',
      'supportedWorkspaces': [1, 2],
      'viewModelBinding': 'composed',
    };

    test('parses valid surface definition', () {
      final surface = SurfaceDef.fromJson({
        ...surfaceJson,
        'panels': {
          'desktop': {
            'left': 'collection_panel',
            'center': 'inspection_panel',
            'right': 'form_panel',
          },
          'mobile': {
            'startingPanel': 'collection_panel',
            'transitions': {'select': 'inspection_panel', 'edit': 'form_panel'},
          },
        },
      });
      expect(surface.key, 'record_view');
      expect(surface.uix, UIX.recordSurface);
      expect(surface.supportedWorkspaces, [1, 2]);
      expect(surface.panels, isNotNull);
      expect(surface.panels!.desktop.left, 'collection_panel');
      expect(surface.panels!.mobile.startingPanel, 'collection_panel');
      expect(surface.validate(), isEmpty);
    });

    test('rejects surface with wrong UIX type', () {
      final surface = SurfaceDef.fromJson({...surfaceJson, 'uix': 10000});
      _expectFirstJuxError(surface.validate(), 'not a surface type');
    });

    test('rejects surface with invalid workspace reference', () {
      final surface = SurfaceDef.fromJson({
        ...surfaceJson,
        'supportedWorkspaces': [999],
      });
      _expectFirstJuxError(surface.validate(), 'Invalid workspace');
    });
  });

  group('PanelDef', () {
    const nameField = {
      'key': 'name',
      'label': 'Name',
      'control': 'text',
      'readOnly': false,
    };
    const panelJson = {
      'key': 'form_panel',
      'schemaVersion': 1,
      'uix': 30000,
      'title': 'Form Panel',
      'dataSchemaRef': 'storage_profile',
      'fields': [
        nameField,
        {'key': 'ttx', 'label': 'Type', 'control': 'select', 'readOnly': false},
      ],
      'commands': [
        {'command': 'save', 'label': 'Save', 'operation': 2001},
        {'command': 'cancel', 'label': 'Cancel'},
      ],
    };

    test('parses valid panel definition', () {
      final panel = PanelDef.fromJson(panelJson);
      expect(panel.key, 'form_panel');
      expect(panel.uix, UIX.formPanel);
      expect(panel.fields, hasLength(2));
      expect(panel.commands, hasLength(2));
      expect(panel.validate(), isEmpty);
    });

    test('rejects panel with duplicate field keys', () {
      final panel = PanelDef.fromJson({
        ...panelJson,
        'fields': [
          nameField,
          {...nameField, 'label': 'Name2'},
        ],
        'commands': [],
      });
      _expectFirstJuxError(panel.validate(), 'Duplicate field keys');
    });
  });
}

void _expectFirstJuxError(List<String> errors, String message) {
  expect(errors, isNotEmpty);
  expect(errors.first, contains(message));
}

WorkspaceDef _juxWorkspace(
  String key,
  String viewKey, {
  UIX uix = UIX.deskWorkspace,
}) => WorkspaceDef(
  key: key,
  schemaVersion: 1,
  uix: uix,
  title: key,
  destinations: [DestinationDef(id: 'home', label: 'Home', viewKey: viewKey)],
  initialDestination: 'home',
);

FullViewDef _juxSurface(String key, {PanelComposition? panels}) => FullViewDef(
  key: key,
  schemaVersion: 1,
  uix: UIX.recordSurface,
  title: key,
  supportedWorkspaces: [UIX.deskWorkspace.i],
  viewModelBinding: 'composed',
  panels: panels,
);

PanelComposition _juxPanelComposition(String panel) => PanelComposition(
  desktop: DesktopPanels(left: panel),
  mobile: MobilePanels(startingPanel: panel, transitions: {}),
);

void _testJuxValidation() {
  group('IUxDef validation with registry', () {
    test('WorkspaceDef validates viewKey references exist', () {
      final workspace = _juxWorkspace('test_workspace', 'missing_view');
      expect(workspace.validate(), isEmpty);
      _expectFirstJuxError(
        workspace.validate({}),
        'viewKey "missing_view" not found',
      );
    });

    test('WorkspaceDef validates viewKey references are surfaces', () {
      const partialView = PartialViewDef(
        key: 'wrong_type',
        schemaVersion: 1,
        uix: UIX.formPanel,
        title: 'Form',
        dataSchemaRef: 'test',
        fields: [],
        commands: [],
      );
      final workspace = _juxWorkspace('test_workspace', partialView.key);
      _expectFirstJuxError(
        workspace.validate({partialView.key: partialView}),
        'must reference a surface',
      );
    });

    test('FullViewDef validates panel references exist', () {
      final surface = _juxSurface(
        'test_view',
        panels: _juxPanelComposition('missing_panel'),
      );
      expect(
        surface.validate({}),
        contains(contains('Panel reference "missing_panel" not found')),
      );
    });

    test('SurfaceDef validates panel references are panels', () {
      final otherSurface = _juxSurface('full1');
      final surface = _juxSurface(
        'test_view',
        panels: _juxPanelComposition(otherSurface.key),
      );
      expect(
        surface.validate({otherSurface.key: otherSurface}),
        contains(contains('"full1" must reference a panel')),
      );
    });

    test('WorkspaceDef validates surface supports workspace type', () {
      final surface = _juxSurface('desktop_only_view');
      final workspace = _juxWorkspace(
        'mobile_workspace',
        surface.key,
        uix: UIX.mobileWorkspace,
      );
      final errors = workspace.validate({surface.key: surface});
      _expectFirstJuxError(errors, 'does not support workspace type');
      expect(errors.first, contains('mobile_workspace'));
    });

    test('Complete definition graph validates successfully', () {
      const collection = PartialViewDef(
        key: 'collection_panel',
        schemaVersion: 1,
        uix: UIX.collectionPanel,
        title: 'Collection',
        dataSchemaRef: 'test',
        fields: [
          FieldBinding(
            key: 'name',
            label: 'Name',
            control: 'text',
            readOnly: true,
          ),
        ],
        commands: [CommandDef(command: 'refresh', label: 'Refresh')],
      );
      final surface = _juxSurface(
        'test_view',
        panels: _juxPanelComposition(collection.key),
      );
      final workspace = _juxWorkspace('test_workspace', surface.key);
      final registry = {
        collection.key: collection,
        surface.key: surface,
        workspace.key: workspace,
      };

      expect(collection.validate(registry), isEmpty);
      expect(surface.validate(registry), isEmpty);
      expect(workspace.validate(registry), isEmpty);
    });
  });

  group('ComposedViewModel state management', () {
    test('compares binary values by content and preserves their type', () {
      final vm = _juxViewModel(_JuxQueryService())
        ..selectRecord({'i': 1, 'data': Uint8List.fromList([1, 2])})
        ..startEdit();
      vm.updateDraft('data', Uint8List.fromList([1, 2]));
      expect(vm.hasUnsavedChanges, isFalse);
      vm.updateDraft('data', <int>[1, 2]);
      expect(vm.hasUnsavedChanges, isTrue);
    });
    test(
      'change lock follows exact values, field presence, and nested edits',
      () async {
        Map<String, dynamic>? sent;
        final original = <String, dynamic>{
          'i': 1,
          'v': 7,
          'name': 'Original',
          'nullable': null,
          'details': {
            'tags': ['one', 'two'],
          },
          'amount': Numeric.parse('1.00'),
        };
        final vm =
            _juxViewModel(
                _JuxQueryService(
                  onSave: (params) {
                    sent = Map.of(params);
                    return _testResult([
                      {'i': 1, 'name': 'Saved'},
                    ]);
                  },
                ),
              )
              ..selectRecord(original)
              ..startEdit();
        expect(vm.hasUnsavedChanges, isFalse);
      final selectedDetails = vm.selectedRecord!['details'] as Map;
      expect(() => (selectedDetails['tags'] as List).add('mutated'), throwsUnsupportedError);
        final draftDetails = vm.draftRecord!['details'] as Map;
        expect(() => (draftDetails['tags'] as List).add('mutated'), throwsUnsupportedError);
        expect(() => vm.updateDraft('i', 2), throwsArgumentError);
        expect(() => vm.updateDraft('v', 8), throwsArgumentError);
        vm.updateDraft('name', 'Original');
        vm.updateDraft('details', {
          'tags': ['one', 'two'],
        });
        expect(vm.hasUnsavedChanges, isFalse);
        vm.updateDraft('name', 'Changed');
        expect(vm.hasUnsavedChanges, isTrue);
        vm.updateDraft('name', 'Original');
        expect(vm.hasUnsavedChanges, isFalse);
        vm.updateDraft('missing', null);
        expect(vm.hasUnsavedChanges, isTrue);
        vm.updateDraft('details', {
          'tags': ['one', 'three'],
        });
        vm.updateDraft('amount', Numeric.parse('1.000'));
        await vm.saveDraft(2001);
        expect(sent, {
          'i': 1,
          'v': 7,
          'missing': null,
          'details': {
            'tags': ['one', 'three'],
          },
          'amount': Numeric.parse('1.000'),
        });
        expect((sent!['amount'] as Numeric).toString(), '1.000');
        expect(original['details'], {
          'tags': ['one', 'two'],
        });
        expect(vm.hasUnsavedChanges, isFalse);
      },
    );

    test(
      'new record defaults are clean and included in create payload',
      () async {
        Map<String, dynamic>? sent;
        final vm =
            _juxViewModel(
                _JuxQueryService(
                  onSave: (params) {
                    sent = Map.of(params);
                    return _testResult([
                      {'i': 9, 'name': 'New'},
                    ]);
                  },
                ),
              )
              ..selectRecord({'i': 0, 'name': '', 'a': 1})
              ..startEdit();
        expect(vm.hasUnsavedChanges, isFalse);
        vm.updateDraft('name', 'New');
        expect(vm.hasUnsavedChanges, isTrue);
        await vm.saveDraft(2001);
        expect(sent, {'i': 0, 'name': 'New', 'a': 1});
      },
    );

    test('saveDraft guards against duplicate calls', () async {
      var saveCount = 0;
      final saveResult = Completer<DataModel>();
      final vm = _editingJuxViewModel(
        _JuxQueryService(
          onSave: (_) {
            saveCount++;
            return saveResult.future;
          },
        ),
      );

      final save = vm.saveDraft(2001);
      await expectLater(vm.saveDraft(2001), throwsStateError);
      saveResult.complete(_testResult([_juxSavedRecord]));
      await save;
      expect(saveCount, 1);
    });

    test('saveDraft allows retry after failure', () async {
      var saveCount = 0;
      final vm = _editingJuxViewModel(
        _JuxQueryService(
          onSave: (_) {
            saveCount++;
            if (saveCount == 1) throw Exception('Network error');
            return _testResult([_juxSavedRecord]);
          },
        ),
      );

      await expectLater(vm.saveDraft(2001), throwsException);
      expect(vm.hasError, isTrue);
      expect(vm.hasUnsavedChanges, isTrue);

      final saved = await vm.saveDraft(2001);
      expect(saved['name'], 'Saved');
      expect(vm.hasUnsavedChanges, isFalse);
      expect(saveCount, 2);
    });

    test('prevents load during save to avoid race condition', () async {
      var saveCount = 0;
      var loadCount = 0;
      final saveResult = Completer<DataModel>();
      final vm = _editingJuxViewModel(
        _JuxQueryService(
          onSave: (_) {
            saveCount++;
            return saveResult.future;
          },
          onLoad: (_) {
            loadCount++;
            return _testResult([
              {'i': 1, 'name': 'Record 1'},
            ]);
          },
        ),
      );

      final save = vm.saveDraft(2001);
      await expectLater(vm.load(listOperationId: 2000), throwsStateError);
      expect(loadCount, 0, reason: 'Load should not execute during save');
      await expectLater(vm.saveDraft(2001), throwsStateError);

      saveResult.complete(_testResult([_juxSavedRecord]));
      await save;
      expect(saveCount, 1, reason: 'Only one save should have executed');

      await vm.load(listOperationId: 2000);
      expect(loadCount, 1, reason: 'Load should work after save completes');
    });

    test('prevents selection changes during save', () async {
      final saveResult = Completer<DataModel>();
      final vm = _editingJuxViewModel(
        _JuxQueryService(onSave: (_) => saveResult.future),
      );
      final save = vm.saveDraft(2001);

      expect(
        () => vm.selectRecord({'i': 2, 'name': 'Other'}),
        throwsStateError,
      );
      expect(vm.clearSelection, throwsStateError);
      expect(vm.startEdit, throwsStateError);
      expect(vm.cancelEdit, throwsStateError);
      expect(() => vm.updateDraft('name', 'Race'), throwsStateError);

      saveResult.complete(_testResult([_juxSavedRecord]));
      await save;
    });

    test('prevents load during save', () async {
      final saveResult = Completer<DataModel>();
      final vm = _editingJuxViewModel(
        _JuxQueryService(
          onSave: (_) => saveResult.future,
          onLoad: (_) => _testResult([
            {'i': 1, 'name': 'Record 1'},
          ]),
        ),
      );
      final save = vm.saveDraft(2001);

      await expectLater(vm.load(listOperationId: 2000), throwsStateError);

      saveResult.complete(_testResult([_juxSavedRecord]));
      await save;
    });
  });
}

const _juxOriginalRecord = {'i': 1, 'name': 'Original'};
const _juxSavedRecord = {'i': 1, 'name': 'Saved'};

ComposedViewModel _juxViewModel(IQueryService service) =>
    ComposedViewModel(queryService: service, fullView: _juxSurface('test'));

ComposedViewModel _editingJuxViewModel(IQueryService service) =>
    _juxViewModel(service)
      ..selectRecord(_juxOriginalRecord)
      ..startEdit()
      ..updateDraft('name', 'Modified');

void _editFirstJuxRecord(ComposedViewModel vm, String name) {
  vm
    ..selectRecord(vm.records.first)
    ..startEdit()
    ..updateDraft('name', name);
}

class _JuxQueryService implements IQueryService {
  _JuxQueryService({this.onLoad, this.onSave});

  final FutureOr<DataModel> Function(Map<String, dynamic>)? onLoad;
  final FutureOr<DataModel> Function(Map<String, dynamic>)? onSave;

  @override
  Future<DataModel> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    final respond = switch (queryId) {
      2000 => onLoad,
      2001 => onSave,
      _ => null,
    };
    if (respond == null) throw StateError('Unexpected query: $queryId');
    return respond(params);
  }

  @override
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    throw UnimplementedError('executeComposedQuery not implemented in test');
  }

  @override
  Future<({DataModel model, Pagination? pagination})> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    throw UnimplementedError('executePagedQuery not implemented in test');
  }
}

class _JuxProfileQueryService implements IQueryService {
  final rows = [
    <String, dynamic>{'i': 1, 'name': 'Profile 1', 'path': '/path/1'},
    <String, dynamic>{'i': 2, 'name': 'Profile 2', 'path': '/path/2'},
  ];
  Future<List<Map<String, dynamic>>>? pendingLoad;
  Future<void>? pendingSave;

  @override
  Future<DataModel> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    switch (queryId) {
      case 2000:
        return _testResult(await pendingLoad ?? rows);
      case 2001:
        await pendingSave;
        final index = rows.indexWhere((row) => row['i'] == params['i']);
        if (index < 0) throw StateError('Record not found: ${params['i']}');
        return _testResult([rows[index] = Map.of(params)]);
      default:
        throw StateError('Unexpected query: $queryId');
    }
  }

  @override
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    throw UnimplementedError('executeComposedQuery not implemented in test');
  }

  @override
  Future<({DataModel model, Pagination? pagination})> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    throw UnimplementedError('executePagedQuery not implemented in test');
  }
}

void _testWorkspaceViewModel() {
  group('ComposedViewModel', () {
    test('load succeeds when no save is in progress', () async {
      final vm = _juxViewModel(_JuxProfileQueryService());

      await vm.load();

      expect(vm.records, hasLength(2));
      expect(vm.records.first['name'], 'Profile 1');
      expect(vm.hasError, isFalse);
    });

    test('loads and updates grouped QueryX root rows', () async {
      final loaded = _testResult([
        {'i': 1, 'name': 'Profile 1'},
        {'i': 2, 'name': 'Profile 2'},
      ]);
      final saved = _testResult([
        {'i': 1, 'name': 'Updated'},
      ]);
      final vm = _juxViewModel(
        _JuxQueryService(
          onLoad: (_) => loaded,
          onSave: (params) {
            expect(params, {'i': 1, 'name': 'Updated'});
            return saved;
          },
        ),
      );

      await vm.load();
      // vm.records converts positional rows to maps
      final expectedRecords = [
        for (var i = 0; i < loaded.data.length; i++)
          {
            for (
              var j = 1;
              j < loaded.meta.length && j - 1 < loaded.data[i].length;
              j++
            )
              loaded.meta[j].c: loaded.data[i][j - 1],
          },
      ];
      expect(vm.records, expectedRecords);
      _editFirstJuxRecord(vm, 'Updated');

      final savedRecord = await vm.saveDraft(2001);
      final expectedSaved = {
        for (
          var i = 1;
          i < saved.meta.length && i - 1 < saved.data[0].length;
          i++
        )
          saved.meta[i].c: saved.data[0][i - 1],
      };
      expect(savedRecord, expectedSaved);
      expect(vm.selectedRecord, expectedSaved);
      expect(vm.records.first, expectedSaved);
      expect(loaded.fieldByCode('name', 0), 'Profile 1');
    });

    test('retains a draft when a grouped save returns no root row', () async {
      final vm = _juxViewModel(
        _JuxQueryService(
          onLoad: (_) => _testResult([
            {'i': 1, 'name': 'Profile 1'},
          ]),
          onSave: (_) => _testResult([]),
        ),
      );

      await vm.load();
      _editFirstJuxRecord(vm, 'Updated');

      await expectLater(vm.saveDraft(2001), throwsFormatException);
      expect(vm.draftRecord?['name'], 'Updated');
      expect(vm.records.first['name'], 'Profile 1');
      expect(vm.isWriting, isFalse);
    });

    test('save wins over stale load when load completes after save', () async {
      final service = _JuxProfileQueryService();
      final vm = _juxViewModel(service);

      await vm.load();
      expect(vm.records, hasLength(2));
      _editFirstJuxRecord(vm, 'Updated Profile');

      final snapshot = List.of(service.rows);
      final loadResult = Completer<List<Map<String, dynamic>>>();
      service.pendingLoad = loadResult.future;
      final load = vm.load();

      // Allow the save timestamp to advance beyond the load timestamp.
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final saved = await vm.saveDraft(2001);
      expect(saved['name'], 'Updated Profile');

      loadResult.complete(snapshot);
      await load;
      final record = vm.records.firstWhere((r) => r['i'] == 1);
      expect(
        record['name'],
        'Updated Profile',
        reason: 'Save should win over stale load',
      );
      expect(vm.selectedRecord?['name'], 'Updated Profile');
    });

    test('load updates records when no save happened during load', () async {
      final service = _JuxProfileQueryService();
      final vm = _juxViewModel(service);

      await vm.load();
      expect(vm.records, hasLength(2));
      service.rows.first['name'] = 'Externally Updated';

      await vm.load();

      final record = vm.records.firstWhere((r) => r['i'] == 1);
      expect(
        record['name'],
        'Externally Updated',
        reason: 'Load should update records when no save is racing',
      );
    });

    test('throws StateError when load is called during active load', () async {
      final loadResult = Completer<List<Map<String, dynamic>>>();
      final service = _JuxProfileQueryService()
        ..pendingLoad = loadResult.future;
      final vm = _juxViewModel(service);
      final load = vm.load();

      await expectLater(
        vm.load(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Load already in progress',
          ),
        ),
      );

      loadResult.complete(service.rows);
      await load;
    });

    test('throws StateError when load is called during save', () async {
      final saveResult = Completer<void>();
      final service = _JuxProfileQueryService()
        ..pendingSave = saveResult.future;
      final vm = _juxViewModel(service);
      await vm.load();
      _editFirstJuxRecord(vm, 'Updated');
      final save = vm.saveDraft(2001);

      await expectLater(
        vm.load(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Cannot load during save',
          ),
        ),
      );

      saveResult.complete();
      await save;
    });
  });
}
