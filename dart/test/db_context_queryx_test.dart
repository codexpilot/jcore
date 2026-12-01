import 'package:jcore/data.dart';
import 'package:jcore/metax.dart';
import 'package:test/test.dart';

// Standard TypeX definitions for tests
final _testTypes = [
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

// Standard FieldX definitions for model 104 (ModelX)
final _testFields104 = [
  FieldX(
    i: 400001,
    d: 0,
    e: 1,
    a: 1,
    dxi: 1,
    n: 'id',
    f: 0,
    mxi: 104,
    ctx: 0,
    dt: 300003,
    c: 'i',
  ),
  FieldX(
    i: 400006,
    d: 0,
    e: 1,
    a: 1,
    dxi: 1,
    n: 'name',
    f: 0,
    mxi: 104,
    ctx: 0,
    dt: 300010,
    c: 'n',
  ),
];

void main() {
  group('DbContext QueryX', () {
    test('activate registers queries and parameters', () {
      final context = DbContext();
      final queries = [
        QueryX(
          i: 207,
          d: 0,
          e: 1,
          a: 1,
          dxi: 1,
          n: 'Get ModelX List',
          f: 0,
          c: 'getmodelx',
          modelId: 104,
          qtx: 520000,
          p: 0,
        ),
        QueryX(
          i: 208,
          d: 0,
          e: 1,
          a: 1,
          dxi: 1,
          n: 'Set ModelX',
          f: 0,
          c: 'setmodelx',
          modelId: 104,
          qtx: 520001,
          p: 0,
        ),
      ];
      final params = [
        ParamX(
          i: 1,
          d: 0,
          e: 1,
          a: 1,
          dxi: 1,
          f: 0,
          qxi: 207,
          n: 'Domain ID',
          c: 'dxi',
          dt: 2,
          req: true,
        ),
        ParamX(
          i: 2,
          d: 0,
          e: 1,
          a: 1,
          dxi: 1,
          f: 0,
          qxi: 207,
          n: 'Limit',
          c: 'limit',
          dt: 2,
          req: false,
        ),
      ];

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: queries,
        params: params,
      );

      expect(context.queries.byId(207), isNotNull);
      expect(context.queries.byId(207)?.c, equals('getmodelx'));
      expect(context.queries.byCode('setmodelx'), isNotNull);
      expect(context.queries.byCode('setmodelx')?.i, equals(208));

      expect(context.params.byQuery(207).length, equals(2));
      expect(context.params.byCode(207, 'dxi'), isNotNull);
      expect(context.params.byCode(207, 'dxi')?.req, isTrue);
      expect(context.params.byCode(207, 'limit')?.req, isFalse);
    });

    test('activate validates query and parameter relationships', () {
      final context = DbContext();

      // Parameter references non-existent query
      expect(
        () => context.activate(
          models: [
            ModelX(
              i: 104,
              d: 0,
              e: 1,
              a: 1,
              dxi: 1,
              n: 'ModelX',
              c: 'modelx',
              mtx: 300004,
              f: 0,
            ),
          ],
          types: _testTypes,
          fields: _testFields104,
          queries: [],
          params: [
            ParamX(
              i: 1,
              d: 0,
              e: 1,
              a: 1,
              dxi: 1,
              f: 0,
              qxi: 999, // Non-existent query
              n: 'Test',
              c: 'test',
              dt: 2,
            ),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('executeQuery validates unknown parameters', () async {
      final context = DbContext();
      final service = _TestQueryService();
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
          ),
        ],
        params: [
          ParamX(
            i: 1,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            f: 0,
            qxi: 207,
            n: 'Valid',
            c: 'valid',
            dt: 2,
          ),
        ],
      );

      await expectLater(
        context.executeQuery(queryId: 207, op: {'unknown': 123}, cache: false),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('executeQuery validates required parameters', () async {
      final context = DbContext();
      final service = _TestQueryService();
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
          ),
        ],
        params: [
          ParamX(
            i: 1,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            f: 0,
            qxi: 207,
            n: 'Required Param',
            c: 'required',
            dt: 2,
            req: true,
          ),
        ],
      );

      await expectLater(
        context.executeQuery(queryId: 207, op: {}, cache: false),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('executeQuery validates request shape for GET', () async {
      final context = DbContext();
      final service = _TestQueryService();
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000, // Even number = GET
          ),
        ],
      );

      // GET should have List data
      await expectLater(
        context.executeQuery(
          queryId: 207,
          data: {'invalid': 'map'},
          cache: false,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('executeQuery validates request shape for single SET', () async {
      final context = DbContext();
      final service = _TestQueryService();
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 208,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Set ModelX',
            f: 0,
            c: 'setmodelx',
            modelId: 104,
            qtx: 520001, // Odd number = SET
            isSingle: true,
          ),
        ],
      );

      // Single SET should reject multiple records
      await expectLater(
        context.executeQuery(
          queryId: 208,
          data: [
            {'i': 1},
            {'i': 2},
          ],
          cache: false,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('getModelListQuery finds designated query', () {
      final context = DbContext();
      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX List',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
            role: 'model_output',
          ),
          QueryX(
            i: 209,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get Single ModelX',
            f: 0,
            c: 'getmodelxsingle',
            modelId: 104,
            qtx: 520000,
            isSingle: true,
          ),
        ],
      );

      final listQuery = context.getModelListQuery(104);
      expect(listQuery.i, equals(207));
      expect(listQuery.role, equals('model_output'));
    });

    test('getModelListQuery falls back to GET non-single', () {
      final context = DbContext();
      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX List',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
            isSingle: false,
          ),
          QueryX(
            i: 209,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get Single ModelX',
            f: 0,
            c: 'getmodelxsingle',
            modelId: 104,
            qtx: 520000,
            isSingle: true,
          ),
        ],
      );

      final listQuery = context.getModelListQuery(104);
      expect(listQuery.i, equals(207));
      expect(listQuery.isSingle, isFalse);
    });

    test('getModelListQuery throws if no list query found', () {
      final context = DbContext();
      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 208,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Set ModelX',
            f: 0,
            c: 'setmodelx',
            modelId: 104,
            qtx: 520001, // SET query only
          ),
        ],
      );

      expect(() => context.getModelListQuery(104), throwsA(isA<StateError>()));
    });

    test('bindModel delivers current cached table immediately', () async {
      final context = DbContext();
      final service = _TestJxQueryService();
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
          ),
        ],
      );

      // Execute a query to populate cache
      await context.executeQuery(queryId: 207, data: const []);

      // Bind after cache is populated
      JxTable? receivedTable;
      int? receivedRevision;
      context.bindModel(
        modelId: 104,
        uiId: 'test-ui-1',
        callback: (table, revision) {
          receivedTable = table;
          receivedRevision = revision;
        },
      );

      // Should receive current table immediately
      expect(receivedTable, isNotNull);
      expect(receivedRevision, greaterThan(0));
    });

    test('bindModel receives notifications on cache updates', () async {
      final context = DbContext();
      final service = _TestJxQueryService();
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
          ),
        ],
      );

      var callCount = 0;
      context.bindModel(
        modelId: 104,
        uiId: 'test-ui-1',
        callback: (table, revision) {
          callCount++;
        },
      );

      // Execute query - should trigger notification
      await context.executeQuery(queryId: 207, data: const []);
      expect(callCount, equals(1));

      // Execute again - should trigger another notification
      await context.executeQuery(queryId: 207, data: const []);
      expect(callCount, equals(2));
    });

    test('unbindModel stops notifications', () async {
      final context = DbContext();
      final service = _TestJxQueryService();
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
          ),
        ],
      );

      var callCount = 0;
      context.bindModel(
        modelId: 104,
        uiId: 'test-ui-1',
        callback: (table, revision) {
          callCount++;
        },
      );

      await context.executeQuery(queryId: 207, data: const []);
      expect(callCount, equals(1));

      // Unbind
      context.unbindModel(modelId: 104, uiId: 'test-ui-1');

      // Execute again - should not trigger notification
      await context.executeQuery(queryId: 207, data: const []);
      expect(callCount, equals(1)); // Still 1
    });

    test('multiple UI instances receive independent notifications', () async {
      final context = DbContext();
      final service = _TestJxQueryService();
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
          ),
        ],
      );

      var calls1 = 0;
      var calls2 = 0;

      context.bindModel(
        modelId: 104,
        uiId: 'ui-1',
        callback: (table, revision) => calls1++,
      );

      context.bindModel(
        modelId: 104,
        uiId: 'ui-2',
        callback: (table, revision) => calls2++,
      );

      await context.executeQuery(queryId: 207, data: const []);
      expect(calls1, equals(1));
      expect(calls2, equals(1));

      // Unbind one
      context.unbindModel(modelId: 104, uiId: 'ui-1');

      await context.executeQuery(queryId: 207, data: const []);
      expect(calls1, equals(1)); // Still 1
      expect(calls2, equals(2)); // Incremented
    });

    test('executeQuery deduplicates concurrent requests', () async {
      final context = DbContext();
      var executeCallCount = 0;
      final service = _TestJxQueryServiceWithDelay(() => executeCallCount++);
      context.setQueryService(service);

      context.activate(
        models: [
          ModelX(
            i: 104,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'ModelX',
            c: 'modelx',
            mtx: 300004,
            f: 0,
          ),
        ],
        types: _testTypes,
        fields: _testFields104,
        queries: [
          QueryX(
            i: 207,
            d: 0,
            e: 1,
            a: 1,
            dxi: 1,
            n: 'Get ModelX',
            f: 0,
            c: 'getmodelx',
            modelId: 104,
            qtx: 520000,
          ),
        ],
      );

      // Start two concurrent requests with identical parameters
      final future1 = context.executeQuery(
        queryId: 207,
        op: {},
        data: const [],
      );
      final future2 = context.executeQuery(
        queryId: 207,
        op: {},
        data: const [],
      );

      // Both should complete
      final result1 = await future1;
      final result2 = await future2;

      // Service should only be called once (deduplication worked)
      expect(executeCallCount, equals(1));

      // Both results should be valid tables
      expect(result1, isA<JxTable>());
      expect(result2, isA<JxTable>());
    });

    test(
      'executeQuery allows different models to refresh concurrently',
      () async {
        final context = DbContext();
        var executeCallCount = 0;
        final service = _TestJxQueryServiceWithDelay(() => executeCallCount++);
        context.setQueryService(service);

        context.activate(
          models: [
            ModelX(
              i: 104,
              d: 0,
              e: 1,
              a: 1,
              dxi: 1,
              n: 'ModelX',
              c: 'modelx',
              mtx: 300004,
              f: 0,
            ),
            ModelX(
              i: 105,
              d: 0,
              e: 1,
              a: 1,
              dxi: 1,
              n: 'FieldX',
              c: 'fieldx',
              mtx: 300004,
              f: 0,
            ),
          ],
          types: _testTypes,
          fields: [
            ..._testFields104,
            FieldX(
              i: 400007,
              d: 0,
              e: 1,
              a: 1,
              dxi: 1,
              n: 'id',
              f: 0,
              mxi: 105,
              ctx: 0,
              dt: 300003,
              c: 'i',
            ),
          ],
          queries: [
            QueryX(
              i: 207,
              d: 0,
              e: 1,
              a: 1,
              dxi: 1,
              n: 'Get ModelX',
              f: 0,
              c: 'getmodelx',
              modelId: 104,
              qtx: 520000,
            ),
            QueryX(
              i: 208,
              d: 0,
              e: 1,
              a: 1,
              dxi: 1,
              n: 'Get ModelX Alternative',
              f: 0,
              c: 'getmodelx2',
              modelId: 105,
              qtx: 520000,
            ),
          ],
        );

        // Start two concurrent requests with DIFFERENT queryIds
        final future1 = context.executeQuery(
          queryId: 207,
          op: {},
          data: const [],
        );
        final future2 = context.executeQuery(
          queryId: 208,
          op: {},
          data: const [],
        );

        // Both should complete
        await future1;
        await future2;

        // Service should be called twice (different queryIds)
        expect(executeCallCount, equals(2));
      },
    );
  });
}

class _TestQueryService implements QueryService {
  @override
  Future<dynamic> executeQuery(int queryId, Map<String, dynamic> params) async {
    return {'data': []};
  }
}

class _TestJxQueryService implements JxQueryService {
  @override
  Future<JxQueryResponse> executeJxQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    return JxQueryResponse(body: '{"data":[[]],"parents":[[]]}');
  }
}

class _TestJxQueryServiceWithDelay implements JxQueryService {
  final void Function() onExecute;

  _TestJxQueryServiceWithDelay(this.onExecute);

  @override
  Future<JxQueryResponse> executeJxQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    onExecute();
    // Add a small delay to ensure concurrent requests overlap
    await Future.delayed(Duration(milliseconds: 10));
    return JxQueryResponse(body: '{"data":[[]],"parents":[[]]}');
  }
}
