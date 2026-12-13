import 'dart:async';
import 'dart:convert';

import 'package:jcore/metax.dart';
import 'package:test/test.dart';

MetaXResponse response(Object data) =>
    (statusCode: 200, bodyBytes: utf8.encode(jsonEncode(data)));

void main() {
  test('late domain and type reads cannot cross a new sign-in', () async {
    final domains = Completer<MetaXResponse>();
    final types = Completer<MetaXResponse>();
    final gateway = ApiGateway(
      baseUri: Uri.parse('https://example.invalid'),
      transport: (_, uri, _, _) async => switch (uri.path) {
        '/api/auth/login' => response({
          'data': [
            [
              {'success': true, 'credential': 'test'},
            ],
          ],
          'meta': [[]],
          'result': {'message': 'successfull'},
        }),
        '/api/getdomainx' => domains.future,
        '/api/core/gettypex' => types.future,
        _ => fail('Unexpected request to ${uri.path}'),
      },
    );
    await gateway.authenticate('first', 'test');
    final changed = throwsA(
      isA<ApiException>().having(
        (e) => e.message,
        'message',
        contains('session changed'),
      ),
    );
    final domainRead = expectLater(gateway.getDomains(), changed);
    final typeRead = expectLater(gateway.getTypeXCatalog(group: 4), changed);
    await gateway.authenticate('second', 'test');
    domains.complete(response([]));
    types.complete(
      response({
        'data': [[]],
        'meta': [[]],
        'result': {'message': 'successfull'},
      }),
    );
    await Future.wait([domainRead, typeRead]);
  });
}
