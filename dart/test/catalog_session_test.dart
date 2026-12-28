import 'dart:async';
import 'dart:convert';

import 'package:jcore/metax.dart';
import 'package:test/test.dart';

ApiResponse response(Object data, {Map<String, String> headers = const {}}) => (
  statusCode: 200,
  headers: headers,
  bodyBytes: utf8.encode(jsonEncode(data)),
);

ApiResponse grouped(
  List<Object> rows, {
  Map<String, String> headers = const {},
}) => response({
  'data': [rows],
  'meta': [[]],
  'result': {'message': 'successfull'},
}, headers: headers);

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
              expect(headers['X-AIX-Contract'], '2');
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
              return grouped([
                {'success': true, 'domainId': confirmed},
              ], headers: selectionHeaders);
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

  group('composed QueryX 217', () {
    const release = {
      'axi': 'aix',
      'dxv': '2601010000',
      'uxv': '2601010000',
      'appx': '1',
      'mjux': '1',
      'jcore': '1',
    };
    const fields = [
      {
        'id': 1,
        'code': 'i',
        'name': 'ID',
        'position': 0,
        'dataTypeName': 'BIGINT',
      },
      {
        'id': 2,
        'code': 'n',
        'name': 'Name',
        'position': 1,
        'dataTypeName': 'TEXT',
      },
    ];
    late ApiGateway gateway;
    late ApiModel model;
    late Completer<void> loading;
    late Completer<void> resume;
    late List<String> postedScopes;
    int? reversedGroup;

    List<Object> meta(int id, String code) {
      final columns = [
        {'i': id * 10 + 1, 'c': 'i', 'n': 'ID', 't': 400000, 'p': id, 'dt': 3},
        {
          'i': id * 10 + 2,
          'c': 'n',
          'n': 'Name',
          't': 400000,
          'p': id,
          'dt': 10000,
        },
      ];
      return [
        {'i': id, 'c': code, 'n': code, 't': 300000, 'p': 0, 'dt': 0},
        ...id == reversedGroup ? columns.reversed : columns,
      ];
    }

    setUp(() async {
      loading = Completer<void>();
      resume = Completer<void>();
      postedScopes = [];
      reversedGroup = null;
      gateway = ApiGateway(
        baseUri: Uri.parse('https://example.invalid'),
        validateProjections: true,
        transport: (_, uri, headers, body) async {
          switch (uri.path) {
            case '/api/auth/login':
              return grouped([
                {'success': true, 'credential': 'test'},
              ]);
            case '/api/versions':
              return grouped([release]);
            case '/api/core/getmodelx':
              return grouped([
                {'i': 104, 'a': 1, 'c': 'modelx', 'n': 'ModelX'},
              ]);
            case '/api/core/getfieldx':
              return grouped([]);
            case '/api/core/getqueryx':
              return grouped([
                for (final id in [207, 217])
                  {
                    'i': id,
                    'a': 1,
                    'qtx': 510000,
                    'table_id': 104,
                    'target_kind': 'table',
                    'c': id == 207 ? 'getmodelx' : 'getmodelxfields',
                    if (id == 217) 'read_resources': ['modelx', 'fieldx'],
                  },
              ]);
            case '/api/workspace/select-domain':
              final id = (jsonDecode(body!) as Map)['domainId'];
              return grouped(
                [
                  {'success': true, 'domainId': id},
                ],
                headers: {'X-SCOPE-ID': '$id'},
              );
            case '/api/meta/fields/217':
              if (!loading.isCompleted) loading.complete();
              await resume.future;
              return grouped([
                {
                  'qxi': 217,
                  'mxi': 104,
                  'fields': fields,
                  'additionalGroups': [
                    {'mxi': 105, 'fields': fields},
                  ],
                },
              ]);
            case '/api/query/217':
              postedScopes.add(headers['X-SCOPE-ID']!);
              return response(
                {
                  'data': [[], []],
                  'meta': [meta(104, 'modelx'), meta(105, 'fieldx')],
                  'result': {'message': 'successfull'},
                },
                headers: {
                  for (final e in release.entries) 'X-AIX-${e.key}': e.value,
                  'X-SCOPE-ID': postedScopes.last,
                  'X-AIX-QXI': '217',
                  'X-AIX-CODEC': '8118',
                },
              );
            default:
              fail('Unexpected request to ${uri.path}');
          }
        },
      );
      await gateway.authenticate('developer', 'test');
      model = (await gateway.syncModels()).single;
      await gateway.selectDomain(-1001);
    });

    Future<void> read() async {
      final groups = await gateway.composed(model, 217, {'i': 5});
      expect(groups.map((group) => group.modelId), [104, 105]);
      expect(groups.every((group) => group.data.isEmpty), isTrue);
    }

    for (final domain in [-1002, -1001]) {
      test(
        'drops a pending read when selecting $domain during schema load',
        () async {
          final rejected = expectLater(read(), throwsA(isA<ApiException>()));
          await loading.future;
          await gateway.selectDomain(domain);
          resume.complete();
          await rejected;
          expect(postedScopes, isEmpty);
          await read();
          expect(postedScopes, ['$domain']);
        },
      );
    }
    for (final id in [104, 105]) {
      test('checks field order in empty group $id on a cached read', () async {
        resume.complete();
        await read();
        reversedGroup = id;
        await expectLater(read(), throwsA(isA<ApiProjectionMismatch>()));
      });
    }
  });

  test('late domain and type reads cannot cross a new sign-in', () async {
    final domains = Completer<ApiResponse>();
    final types = Completer<ApiResponse>();
    final gateway = ApiGateway(
      baseUri: Uri.parse('https://example.invalid'),
      transport: (_, uri, headers, body) async {
        if (uri.path == '/api/query/201') {
          expect(headers.containsKey('X-SCOPE-ID'), isFalse);
          expect(headers['X-AIX-DXV'], '2601010000');
          expect(jsonDecode(body!), {
            'op': [
              {'a': 1},
            ],
            'data': [],
          });
          return domains.future;
        }
        return switch (uri.path) {
          '/api/auth/login' => response({
            'data': [
              [
                {'success': true, 'credential': 'test'},
              ],
            ],
            'meta': [[]],
            'result': {'message': 'successfull'},
          }),
          '/api/versions' => grouped([
            {
              'axi': 'aix',
              'dxv': '2601010000',
              'uxv': '2601010000',
              'appx': '1',
              'mjux': '1',
              'jcore': '1',
            },
          ]),
          '/api/core/getmodelx' => grouped([
            {'i': 101, 'a': 1, 'c': 'domainx', 'n': 'DomainX'},
          ]),
          '/api/core/getfieldx' => grouped([]),
          '/api/core/getqueryx' => grouped([
            {
              'i': 201,
              'a': 1,
              'c': 'getdomainx',
              'qtx': 510000,
              'table_id': 101,
              'target_kind': 'table',
            },
          ]),
          '/api/core/gettypex' => types.future,
          _ => fail('Unexpected request to ${uri.path}'),
        };
      },
    );
    await gateway.authenticate('first', 'test');
    await expectLater(gateway.getDomains(), throwsA(isA<ApiException>()));
    await gateway.syncModels();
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
