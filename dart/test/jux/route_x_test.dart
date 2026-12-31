import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  Map<String, dynamic> route(
    String type, {
    String path = '/items/{id}',
    String code = 'item.inspect',
    String destination = 'items',
  }) => {
    'c': code,
    'destination': destination,
    'intent': 'inspect',
    'path': path,
    'parameters': {'id': type},
  };

  for (final (type, id) in <(String, Object)>[
    ('integer', 2147483647),
    ('bigint', BigInt.parse('9223372036854775807')),
    ('uuid', 'bca933ba-e4fe-4e8a-bb47-1d7aa92de884'),
  ]) {
    test('round-trip a canonical $type record identity', () {
      final routes = RouteXCatalog.fromJson([route(type)]);
      final template = routes.routes['item.inspect']!;
      final path = template.path({'id': id});
      expect(path, '/items/$id');
      final parsed = routes.match(path)!;
      expect(parsed.route, same(template));
      expect(parsed.arguments, {'id': id});
      expect(template.path(parsed.arguments), path);
      expect(
        () => template.path({'id': id, 'write': 'save'}),
        throwsArgumentError,
      );
      expect(() => template.path({'id': 1.0}), throwsArgumentError);
    });
  }

  test('reject malformed, overflowing, absolute or ambiguous inputs', () {
    final catalog = RouteXCatalog.fromJson([route('bigint')]);
    for (final path in [
      '/items/0',
      '/items/-1',
      '/items/01',
      '/items/+8',
      '/items/9223372036854775808',
      '/items/3.0',
      '/items/1e2',
      '/items/3/',
      '/items//3',
      '/items/3?i=4&i=5',
      '/items/3#edit',
      '/items/%33',
      '/items/../items/3',
      'https://example.com/items/3',
      '//example.com/items/3',
    ]) {
      expect(catalog.match(path), isNull, reason: path);
    }
    expect(
      RouteXCatalog.fromJson([route('integer')]).match('/items/2147483648'),
      isNull,
    );
    expect(
      RouteXCatalog.fromJson([route('uuid')]).match('/items/1234'),
      isNull,
    );
  });

  test('templates reject duplicate names, overlapping numeric types, repeated parameters and handlers', () {
    for (final invalid in [
      [route('integer'), route('bigint')],
      [
        route('integer'),
        route('bigint', code: 'row.inspect', destination: 'rows'),
      ],
      [route('integer', path: '/items/{id}/{id}')],
      [route('integer', path: '/items/{unknown}')],
      [route('integer', path: '/items/{id}?op=save')],
      [route('integer', code: 'bad name')],
      [route('number')],
      [route('integer')..['intent'] = 'save'],
      [route('integer')..['handler'] = 'delete'],
      [
        route('integer')..['parameters'] = {'id': 'integer', 'side': 'integer'},
      ],
    ]) {
      expect(() => RouteXCatalog.fromJson(invalid), throwsFormatException);
    }
  });
}
