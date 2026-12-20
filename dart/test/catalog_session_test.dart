import 'dart:async';
import 'dart:convert';

import 'package:jcore/metax.dart';
import 'package:test/test.dart';

ApiResponse response(Object data, {Map<String, String> headers = const {}}) => (
  statusCode: 200,
  headers: headers,
  bodyBytes: utf8.encode(jsonEncode(data)),
);

void main() {
  group('X-SCOPE-ID', () {
    late ApiGateway gateway;
    late Map<String, String> selectionHeaders;
    int confirmed = -1001;
    setUp(() async {
      confirmed = -1001;
      selectionHeaders = {'x-scope-id': '-1001'};
      gateway = ApiGateway(
        baseUri: Uri.parse('https://example.invalid'),
        transport: (_, uri, headers, body) async {
          expect(headers, isNot(contains('X-SCOPE-ID')));
          switch (uri.path) {
            case '/api/auth/login':
              return response({
                'data': [
                  [
                    {'success': true, 'credential': 'test'},
                  ],
                ],
                'meta': [[]],
                'result': {'message': 'successfull'},
              });
            case '/api/workspace/select-domain':
              expect(headers['Authorization'], 'Bearer test');
              return response({
                'success': true,
                'domainId': confirmed,
              }, headers: selectionHeaders);
            case '/api/auth/logout':
              return response({});
            default:
              fail('Unexpected request');
          }
        },
      );
      await gateway.authenticate('user', 'test');
    });

    test('accepts signed levels and clears the scope on sign-out', () async {
      await gateway.selectDomain(-1001);
      expect(gateway.selectedDomainId, -1001);
      selectionHeaders = {'X-Scope-Id': '-1001_9007199254740993_-7'};
      await gateway.selectDomain(-1001);
      expect(gateway.selectedDomainId, -1001);
      confirmed = 7;
      selectionHeaders = {'X-SCOPE-ID': '7'};
      await gateway.selectDomain(7);
      expect(gateway.selectedDomainId, 7);
      await gateway.signOut();
      expect(gateway.selectedDomainId, isNull);
    });

    test(
      'rejects invalid and mismatched confirmations before binding',
      () async {
        for (final headers in <Map<String, String>>[
          {},
          {'X-SCOPE-ID': '1001'},
          {'X-SCOPE-ID': '-10010'},
          {'X-SCOPE-ID': '-1001-'},
          {'X-SCOPE-ID': '-1001-42'},
          {'X-SCOPE-ID': '-1001__7'},
          {'X-SCOPE-ID': '-1001_'},
          {'X-SCOPE-ID': '-1001, -1001'},
          {'X-SCOPE-ID': '-1001', 'x-scope-id': '-1001'},
        ]) {
          selectionHeaders = headers;
          await expectLater(
            gateway.selectDomain(-1001),
            throwsA(isA<ApiException>()),
          );
          expect(gateway.selectedDomainId, isNull);
        }
        selectionHeaders = {'X-SCOPE-ID': '-1001'};
        confirmed = 7;
        await expectLater(
          gateway.selectDomain(-1001),
          throwsA(isA<ApiException>()),
        );
        expect(gateway.selectedDomainId, isNull);
      },
    );
  });

  test('late domain and type reads cannot cross a new sign-in', () async {
    final domains = Completer<ApiResponse>();
    final types = Completer<ApiResponse>();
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
