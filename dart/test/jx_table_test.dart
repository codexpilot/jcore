import 'package:jcore/data.dart';
import 'package:test/test.dart';

void main() {
  group('JxTable grouped format', () {
    test('decodes simple result with single group', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'invoice',
        n: 'Invoice',
        mtx: 310000,
        schema: [
          {
            401: MetaField(c: 'i', n: 'ID', dtxi: 3),
            402: MetaField(c: 'n', n: 'Name', dtxi: 10000),
            403: MetaField(c: 'amount', n: 'Amount', dtxi: 20000),
          },
        ],
      );

      final table = JxTable.fromJson(
        body: '{"data":[[{"i":"1001","n":"INV-1001","amount":"2500.00"},'
            '{"i":"1002","n":"INV-1002","amount":"1750.50"}]],'
            '"parents":[[]]}',
        meta: meta,
      );

      expect(table.groupCount, 1);
      expect(table.rowCount(0), 2);
      // INT64 strings are converted to BigInt
      expect(table.fieldByCode(0, 0, 'i'), BigInt.from(1001));
      expect(table.fieldByCode(0, 0, 'n'), 'INV-1001');
      // NUMERIC strings are converted to Numeric
      expect(table.fieldByCode(0, 0, 'amount'), Numeric.parse('2500.00'));
      expect(table.fieldByCode(0, 1, 'amount'), Numeric.parse('1750.50'));
      expect(table.fieldById(0, 0, 402), 'INV-1001');
    });

    test('decodes composed result with parent-child relationships', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'invoice',
        n: 'Invoice',
        mtx: 370000,
        schema: [
          {
            401: MetaField(c: 'i', n: 'ID', dtxi: 3),
            402: MetaField(c: 'n', n: 'Invoice Number', dtxi: 10000),
          },
          {
            501: MetaField(c: 'i', n: 'Line ID', dtxi: 3),
            502: MetaField(c: 'qty', n: 'Quantity', dtxi: 2),
          },
        ],
      );

      final table = JxTable.fromJson(
        body: '{"data":[['
            '{"i":"1001","n":"INV-1001"},'
            '{"i":"1002","n":"INV-1002"}'
            '],[{'
            '"i":"501","qty":2'
            '},{'
            '"i":"502","qty":4'
            '},{'
            '"i":"503","qty":1'
            '}]],'
            '"parents":[[],[0,0,1]]}',
        meta: meta,
      );

      expect(table.groupCount, 2);
      expect(table.rowCount(0), 2);
      expect(table.rowCount(1), 3);

      // Root rows
      expect(table.fieldByCode(0, 0, 'n'), 'INV-1001');
      expect(table.fieldByCode(0, 1, 'n'), 'INV-1002');

      // Child rows
      expect(table.fieldByCode(1, 0, 'qty'), 2);
      expect(table.fieldByCode(1, 1, 'qty'), 4);
      expect(table.fieldByCode(1, 2, 'qty'), 1);

      // Parent relationships
      expect(table.parentOffset(1, 0), 0);
      expect(table.parentOffset(1, 1), 0);
      expect(table.parentOffset(1, 2), 1);

      // Child lookups
      expect(table.childRowIndices(
        parentGroupIndex: 0,
        parentRowIndex: 0,
        childGroupIndex: 1,
      ), [0, 1]);
      expect(table.childRowIndices(
        parentGroupIndex: 0,
        parentRowIndex: 1,
        childGroupIndex: 1,
      ), [2]);
    });

    test('handles empty result', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'invoice',
        n: 'Invoice',
        mtx: 310000,
        schema: [{401: MetaField(c: 'i', n: 'ID', dtxi: 3)}],
      );

      final table = JxTable.fromJson(
        body: '{"data":[[]],"parents":[[]]}',
        meta: meta,
      );

      expect(table.groupCount, 1);
      expect(table.rowCount(0), 0);
    });

    test('handles empty child group', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'invoice',
        n: 'Invoice',
        mtx: 370000,
        schema: [
          {401: MetaField(c: 'i', n: 'ID', dtxi: 3)},
          {501: MetaField(c: 'i', n: 'Line ID', dtxi: 3)},
        ],
      );

      final table = JxTable.fromJson(
        body: '{"data":[[{"i":"1001"}],[]],"parents":[[],[]]}',
        meta: meta,
      );

      expect(table.groupCount, 2);
      expect(table.rowCount(0), 1);
      expect(table.rowCount(1), 0);
    });

    test('converts numeric strings to typed objects', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'test',
        n: 'Test',
        mtx: 310000,
        schema: [
          {
            401: MetaField(c: 'big_int', n: 'Big Integer', dtxi: 3),
            402: MetaField(c: 'decimal', n: 'Decimal', dtxi: 20000),
          },
        ],
      );

      final table = JxTable.fromJson(
        body: '{"data":[[{"big_int":"9007199254740993",'
            '"decimal":"1234.5000"}]],"parents":[[]]}',
        meta: meta,
      );

      // INT64 strings are converted to BigInt
      expect(table.fieldByCode(0, 0, 'big_int'), BigInt.parse('9007199254740993'));
      // NUMERIC strings are converted to Numeric
      expect(table.fieldByCode(0, 0, 'decimal'), Numeric.parse('1234.5000'));
    });

    test('creates mutable draft from immutable row', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'invoice',
        n: 'Invoice',
        mtx: 310000,
        schema: [{401: MetaField(c: 'n', n: 'Name', dtxi: 10000)}],
      );

      final table = JxTable.fromJson(
        body: '{"data":[[{"n":"Original"}]],"parents":[[]]}',
        meta: meta,
      );

      final draft = table.draftRow(0, 0);
      draft['n'] = 'Modified';

      expect(table.fieldByCode(0, 0, 'n'), 'Original');
      expect(draft['n'], 'Modified');
    });

    test('validates group count matches parent count', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'test',
        n: 'Test',
        mtx: 310000,
        schema: [{401: MetaField(c: 'i', n: 'ID', dtxi: 3)}],
      );

      expect(
        () => JxTable.fromJson(
          body: '{"data":[[]],"parents":[[],[]]}',
          meta: meta,
        ),
        throwsFormatException,
      );
    });

    test('validates parent offset counts match row counts', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'test',
        n: 'Test',
        mtx: 370000,
        schema: [
          {401: MetaField(c: 'i', n: 'ID', dtxi: 3)},
          {501: MetaField(c: 'i', n: 'Child ID', dtxi: 3)},
        ],
      );

      expect(
        () => JxTable.fromJson(
          body: '{"data":[[{"i":"1"}],[{"i":"2"}]],"parents":[[],[]]}',
          meta: meta,
        ),
        throwsFormatException,
      );
    });

    test('validates root group has empty parents', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'test',
        n: 'Test',
        mtx: 310000,
        schema: [{401: MetaField(c: 'i', n: 'ID', dtxi: 3)}],
      );

      expect(
        () => JxTable.fromJson(
          body: '{"data":[[{"i":"1"}]],"parents":[[0]]}',
          meta: meta,
        ),
        throwsFormatException,
      );
    });

    test('requires at least one group', () {
      const meta = Meta(
        i: 1,
        d: 0,
        c: 'test',
        n: 'Test',
        mtx: 310000,
        schema: [{401: MetaField(c: 'i', n: 'ID', dtxi: 3)}],
      );

      expect(
        () => JxTable.fromJson(
          body: '{"data":[],"parents":[]}',
          meta: meta,
        ),
        throwsFormatException,
      );
    });
  });
}
