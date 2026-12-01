import 'package:jcore/data.dart';
import 'package:test/test.dart';

void main() {
  test('holds the model header and maps field IDs to field properties', () {
    const meta = Meta(
      i: 1,
      d: 6,
      c: 'invoice',
      n: 'Invoice',
      mtx: 310000,
      txis: [9],
      schema: [
        {
          401: MetaField(c: 'customer_id', n: 'Customer', dtxi: 3, fk: true),
          402: MetaField(c: 'n', n: 'Name', dtxi: 10000),
        },
      ],
    );

    expect(meta.i, 1);
    expect(meta.d, 6);
    expect(meta.c, 'invoice');
    expect(meta.n, 'Invoice');
    expect(meta.mtx, 310000);
    expect(meta.txis, [9]);
    expect(meta.schema.single.keys, [401, 402]);

    final customer = meta.schema.single[401]!;
    expect(customer.c, 'customer_id');
    expect(customer.n, 'Customer');
    expect(customer.dtxi, 3);
    expect(customer.fk, isTrue);
    expect(meta.schema.single[402]!.fk, isFalse);
  });

  test('holds the root schema before component schemas', () {
    const meta = Meta(
      i: 1,
      d: 6,
      c: 'invoice',
      n: 'Invoice',
      mtx: 370000,
      schema: [
        {},
        {501: MetaField(c: 'qty', n: 'Quantity', dtxi: 2)},
        {601: MetaField(c: 'amount', n: 'Amount', dtxi: 20000)},
      ],
    );

    expect(meta.schema.map((fields) => fields.keys.toList()), [
      [],
      [501],
      [601],
    ]);
  });

  test('defaults to no table links and one empty root schema', () {
    const meta = Meta(i: 1, d: 6, c: 'invoice', n: 'Invoice', mtx: 300000);

    expect(meta.txis, isEmpty);
    expect(meta.schema.single, isEmpty);
  });
}
