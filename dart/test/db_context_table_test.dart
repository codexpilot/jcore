import 'dart:async';

import 'package:jcore/data.dart';
import 'package:test/test.dart';

void main() {
  test(
    'decodes one transport response using the requested field schema',
    () async {
      final service = _TestJxService((queryId, params) async {
        expect(queryId, 70);
        expect(params, {'limit': 2});
        return const JxQueryResponse(
          body:
              '{"data":[[{"number":"INV-001","amount":"9007199254740993.0100"},'
              '{"number":"INV-002","amount":null}]],"parents":[[]]}',
        );
      });
      final db = DbContext(queryService: service);
      final table = await db.fetchTable(
        queryId: 70,
        meta: _invoice,
        params: {'limit': 2},
      );

      expect(table.meta, same(_invoice));
      expect(table.rowCount(0), 2);
      expect(table.fieldByCode(0, 0, 'number'), 'INV-001');
      expect(table.fieldById(0, 0, 42).toString(), '9007199254740993.0100');
      expect(table.rowAt(0, 1), containsPair('amount', null));
      expect(service.calls, 1);
    },
  );

  test('keeps the declared schema in an empty result', () async {
    final service = _TestJxService((_, _) async => _empty);
    final db = DbContext(queryService: service);
    final table = await db.fetchTable(queryId: 70, meta: _invoice);
    expect(table.meta, same(_invoice));
    expect(table.rowCount(0), 0);
  });

  test(
    'rejects a response that arrives after its context is cleared',
    () async {
      final response = Completer<JxQueryResponse>();
      final service = _TestJxService((_, _) => response.future);
      final db = DbContext(queryService: service);
      final pending = db.fetchTable(queryId: 70, meta: _invoice);
      final rejected = expectLater(pending, throwsStateError);

      db.clear();
      response.complete(_empty);
      await rejected;
    },
  );

  test('preserves child rows for their originating parents', () async {
    const composed = Meta(
      i: 1,
      d: 0,
      c: 'invoice',
      n: 'Invoice',
      mtx: 370000,
      schema: [
        _invoiceFields,
        {20: MetaField(c: 'i', n: 'Line ID', dtxi: 3)},
      ],
    );
    final service = _TestJxService((_, _) async {
      return const JxQueryResponse(
        body:
            '{"data":[[{"number":"INV-001"},{"number":"INV-002"}],'
            '[{"i":"9007199254740993"}]],"parents":[[],[1]]}',
      );
    });
    final db = DbContext(queryService: service);
    final table = await db.fetchTable(queryId: 70, meta: composed);
    expect(
      table.childRowIndices(
        parentGroupIndex: 0,
        parentRowIndex: 0,
        childGroupIndex: 1,
      ),
      isEmpty,
    );
    expect(
      table.childRowIndices(
        parentGroupIndex: 0,
        parentRowIndex: 1,
        childGroupIndex: 1,
      ),
      [0],
    );
    expect(table.fieldByCode(1, 0, 'i'), BigInt.parse('9007199254740993'));
  });
}

const _invoiceFields = {
  12: MetaField(c: 'number', n: 'Invoice Number', dtxi: 10000),
  42: MetaField(c: 'amount', n: 'Total Amount', dtxi: 20000),
};
const _invoice = Meta(
  i: 1,
  d: 0,
  c: 'invoice',
  n: 'Invoice',
  mtx: 310000,
  schema: [_invoiceFields],
);
const _empty = JxQueryResponse(body: '{"data":[[]],"parents":[[]]}');

class _TestJxService implements JxQueryService {
  _TestJxService(this.respond);

  final Future<JxQueryResponse> Function(int, Map<String, dynamic>) respond;
  int calls = 0;

  @override
  Future<JxQueryResponse> executeJxQuery(
    int queryId,
    Map<String, dynamic> params,
  ) {
    calls++;
    return respond(queryId, params);
  }
}
