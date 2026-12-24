import 'dart:async';

import 'package:jcore/data.dart';
import 'package:test/test.dart';

const _modelId = 104;
const _childId = 105;
const _invoiceId = 501;
final _read = ModelQueryBinding(
  queryId: 207,
  modelId: _modelId,
  refreshesCache: true,
);

void main() {
  group('Related collection reads', () {
    late DbContext db;
    late _CacheService service;
    bool allowed = true;
    bool compatible = true;
    var result = _model(_modelId, [7]);
    void bind({bool complete = true, bool page = false}) {
      service = _CacheService(
        flat: (_, params) async {
          if (params.isEmpty) {
            final full = _model(_modelId, [7, 8]);
            return page
                ? DataModel(
                    meta: full.meta,
                    data: full.data,
                    pagination: const Pagination(
                      limit: 2,
                      offset: 0,
                      hasMore: true,
                    ),
                  )
                : full;
          }
          expect(params, {'i': BigInt.from(7)});
          return result;
        },
      );
      db = DbContext(queryService: service)
        ..registerModelQueries([
          ModelQueryBinding(
            queryId: 207,
            modelId: _modelId,
            refreshesCache: true,
            completeCollection: complete,
          ),
          ModelQueryBinding(
            queryId: 208,
            modelId: _modelId,
            invalidatesModelIds: {_modelId},
          ),
        ]);
      final sub = _subscribe(db, 'standalone', (_) {});
      addTearDown(sub.close);
    }

    Future<DataModel> read({
      int id = 7,
      RelationshipPolicy policy = RelationshipPolicy.cacheFirst,
    }) => db.readRelated(
      queryId: 207,
      modelId: _modelId,
      field: 'i',
      parentId: BigInt.from(id),
      authorized: () => allowed,
      compatible: (_) => compatible,
      policy: policy,
    );
    setUp(() {
      allowed = compatible = true;
      result = _model(_modelId, [7]);
    });
    test('complete matching and empty subsets are local and never replace the full snapshot', () async {
      bind();
      final full = await db.refreshModel(_modelId);
      expect((await read()).data, [
        [7],
      ]);
      expect((await read(id: 9)).data, isEmpty);
      expect(service.flatCalls, [207]);
      await read(policy: RelationshipPolicy.serverFirst);
      expect(service.flatCalls, [207, 207]);
      expect(db.getModelSnapshot(_modelId), same(full));
      expect(full.root.data, hasLength(2));
    });
    for (final situation in ['partial', 'page', 'stale', 'incompatible']) {
      test('$situation snapshots require a filtered server read', () async {
        bind(complete: situation != 'partial', page: situation == 'page');
        await db.refreshModel(_modelId);
        if (situation == 'stale') db.markQueryWritten(208);
        compatible = situation != 'incompatible';
        expect((await read()).data, [
          [7],
        ]);
        expect(service.flatCalls, [207, 207]);
        expect(db.getCachedModel(_modelId)!.data, hasLength(2));
      });
    }
    test('denied access precedes the cache and the transport', () async {
      bind();
      allowed = false;
      await expectLater(read(), throwsStateError);
      expect(service.flatCalls, isEmpty);
      await db.refreshModel(_modelId);
      await expectLater(read(), throwsStateError);
      expect(service.flatCalls, [207]);
    });
    test(
      'rejects the wrong parent and an expired grant during a read',
      () async {
        bind();
        result = _model(_modelId, [8]);
        await expectLater(read(), throwsFormatException);
        result = _model(_modelId, [7]);
        final future = read();
        allowed = false;
        await expectLater(future, throwsStateError);
        expect(db.getModelSnapshot(_modelId), isNull);
      },
    );
  });
  group('DbContext ModelX cache', () {
    test(
      'shares a refresh and evicts the snapshot on the last close',
      () async {
        final response = Completer<DataModel>();
        final service = _CacheService(flat: (_, _) => response.future);
        final context = DbContext(queryService: service)
          ..registerModelQueries([_read]);
        final deliveries = <ModelCacheSnapshot>[];
        final first = _subscribe(context, 'catalog-a', deliveries.add);
        final second = _subscribe(
          context,
          'catalog-b',
          deliveries.add,
          dataSource: 'lookup',
        );

        expect(
          context
              .modelConsumers(_modelId)
              .map(
                (consumer) =>
                    (consumer.uxId, consumer.instanceId, consumer.dataSource),
              ),
          unorderedEquals([
            ('modelx', 'catalog-a', 'records'),
            ('modelx', 'catalog-b', 'lookup'),
          ]),
        );
        final refreshA = context.refreshModel(_modelId);
        final refreshB = context.refreshModel(_modelId);
        response.complete(_model(_modelId, [42]));
        final published = await refreshA;
        expect(await refreshB, same(published));
        expect(service.flatCalls, [207]);
        expect(published.root.fieldByCode('i', 0), 42);
        expect(deliveries, [published, published]);

        ModelCacheSnapshot? seenByLateSubscriber;
        final lateSubscription = _subscribe(
          context,
          'catalog-c',
          (value) => seenByLateSubscriber = value,
        );
        expect(seenByLateSubscriber, same(published));
        first.close();
        first.close();
        second.close();
        expect(context.getModelSnapshot(_modelId), same(published));
        expect(context.modelConsumers(_modelId), hasLength(1));

        lateSubscription.close();
        expect(context.modelConsumers(_modelId), isEmpty);
        expect(context.getModelSnapshot(_modelId), isNull);
        expect(context.modelQuery(207)?.modelId, _modelId);
      },
    );

    test('a retired entry cannot publish into a reopened entry', () async {
      final oldResponse = Completer<DataModel>();
      final newResponse = Completer<DataModel>();
      var count = 0;
      final service = _CacheService(
        flat: (_, _) => count++ == 0 ? oldResponse.future : newResponse.future,
      );
      final context = DbContext(queryService: service)
        ..registerModelQueries([_read]);

      final closed = _subscribe(context, 'catalog', (_) {
        fail('A closed subscription received a result.');
      });
      final retired = _settleRetiredRefresh(context.refreshModel(_modelId));
      closed.close();

      final seen = <ModelCacheSnapshot>[];
      final reopened = _subscribe(context, 'catalog', seen.add);
      addTearDown(reopened.close);
      final newRefresh = context.refreshModel(_modelId);
      oldResponse.complete(_model(_modelId, [1]));
      await retired;
      expect(context.getModelSnapshot(_modelId), isNull);
      expect(seen, isEmpty);

      newResponse.complete(_model(_modelId, [2]));
      final current = await newRefresh;
      expect(current.root.fieldByCode('i', 0), 2);
      expect(seen, [current]);
      expect(service.flatCalls, [207, 207]);
    });

    test('stores ordered composed groups in the root entry only', () async {
      final root = _model(_invoiceId, [20]);
      final emptyChild = _model(_childId, []);
      final secondChild = _model(_childId, [38]);
      final result = [root, emptyChild, secondChild];
      final service = _CacheService(composed: (_, _) async => result);
      final context = DbContext(queryService: service)
        ..registerModelQueries([
          ModelQueryBinding(
            queryId: 800,
            modelId: _invoiceId,
            refreshesCache: true,
            composedGroupIds: [_invoiceId, _childId, _childId],
          ),
        ]);
      final delivered = <ModelCacheSnapshot>[];
      final subscription = _subscribe(
        context,
        'invoice-a',
        delivered.add,
        modelId: _invoiceId,
      );

      final snapshot = await context.refreshModel(_invoiceId);
      expect(service.composedCalls, [800]);
      expect(context.modelQuery(800)?.composedGroupIds, [
        _invoiceId,
        _childId,
        _childId,
      ]);
      expect(snapshot.root, same(root));
      expect(snapshot.groups, [root, emptyChild, secondChild]);
      expect(delivered, [snapshot]);
      expect(context.getModelSnapshot(_childId), isNull);

      result.clear();
      expect(snapshot.groups, [root, emptyChild, secondChild]);
      subscription.close();
      expect(context.getModelSnapshot(_invoiceId), isNull);
    });

    test(
      'a result without ModelX descriptors does not replace the snapshot',
      () async {
        var calls = 0;
        final service = _CacheService(
          flat: (_, _) async => calls++ == 0
              ? _model(_modelId, [42])
              : DataModel(data: [], meta: []),
        );
        final context = DbContext(queryService: service)
          ..registerModelQueries([_read]);
        final seen = <ModelCacheSnapshot>[];
        final subscription = _subscribe(context, 'catalog', seen.add);
        addTearDown(subscription.close);

        final baseline = await context.refreshModel(_modelId);
        await expectLater(
          context.refreshModel(_modelId),
          throwsA(isA<FormatException>()),
        );

        expect(context.getModelSnapshot(_modelId), same(baseline));
        expect(seen, [baseline]);
      },
    );

    test('a published snapshot isolates nested field values', () async {
      final details = <String, dynamic>{
        'labels': ['before'],
      };
      final service = _CacheService(
        flat: (_, _) async => DataModel(
          data: [
            [details],
          ],
          meta: [
            Metadata(
              i: _modelId,
              c: 'model',
              n: 'Model',
              t: 310000,
              p: 0,
              dt: 0,
            ),
            Metadata(
              i: 1,
              c: 'details',
              n: 'Details',
              t: 400000,
              p: _modelId,
              dt: 7,
            ),
          ],
        ),
      );
      final context = DbContext(queryService: service)
        ..registerModelQueries([_read]);
      final consumer = _subscribe(context, 'catalog', (_) {});
      addTearDown(consumer.close);

      final snapshot = await context.refreshModel(_modelId);
      (details['labels'] as List<String>).add('outside edit');
      final stored =
          snapshot.root.fieldByCode('details', 0) as Map<String, dynamic>;
      expect(stored['labels'], ['before']);
      expect(() => (stored['labels'] as List).clear(), throwsUnsupportedError);
    });

    for (final invalidResult in [
      _model(_modelId, [2]),
      _model(_modelId, []),
    ]) {
      test('invalidates the cache before rejecting an invalid saved row '
          '(rows: ${invalidResult.data.length})', () async {
        final inFlight = Completer<DataModel>();
        var reads = 0;
        final service = _CacheService(
          flat: (queryId, _) {
            if (queryId == 208) return Future.value(invalidResult);
            return reads++ == 0
                ? Future.value(_model(_modelId, [1]))
                : inFlight.future;
          },
        );
        final context = DbContext(queryService: service)
          ..registerModelQueries([
            _read,
            ModelQueryBinding(
              queryId: 208,
              modelId: _modelId,
              invalidatesModelIds: {_modelId},
            ),
          ]);
        final seen = <ModelCacheSnapshot>[];
        final subscription = _subscribe(context, 'catalog', seen.add);
        addTearDown(subscription.close);
        final baseline = await context.refreshModel(_modelId);
        final retired = _settleRetiredRefresh(context.refreshModel(_modelId));
        final draft = RecordX(modelId: _modelId, recordId: 1, schemaVersion: 1);

        await expectLater(
          context.saveChanges(draft, queryId: 208),
          throwsA(isA<FormatException>()),
        );
        final stale = context.getModelSnapshot(_modelId);
        expect(stale?.isStale, isTrue);
        expect(stale?.root, same(baseline.root));
        expect(seen, [baseline, stale]);

        inFlight.complete(_model(_modelId, [99]));
        await retired;
        expect(context.getModelSnapshot(_modelId), same(stale));
        expect(seen, [baseline, stale]);
      });
    }

    test('a registered write makes affected snapshots stale', () async {
      final service = _CacheService(
        flat: (queryId, _) async =>
            _model(queryId == 207 ? _modelId : _childId, [1]),
      );
      final context = DbContext(queryService: service)
        ..registerModelQueries([
          _read,
          ModelQueryBinding(
            queryId: 305,
            modelId: _childId,
            refreshesCache: true,
          ),
          ModelQueryBinding(
            queryId: 208,
            modelId: _modelId,
            invalidatesModelIds: {_modelId, _childId},
          ),
        ]);
      final first = _subscribe(context, 'catalog', (_) {});
      final dependent = _subscribe(
        context,
        'details',
        (_) {},
        modelId: _childId,
      );
      addTearDown(first.close);
      addTearDown(dependent.close);
      final original = await context.refreshModel(_modelId);
      final originalChild = await context.refreshModel(_childId);

      context.markQueryWritten(208);

      expect(context.modelQuery(208)?.invalidatesModelIds, {
        _modelId,
        _childId,
      });
      final stale = context.getModelSnapshot(_modelId);
      final staleChild = context.getModelSnapshot(_childId);
      expect(stale?.root, same(original.root));
      expect(stale?.isStale, isTrue);
      expect(staleChild?.root, same(originalChild.root));
      expect(staleChild?.isStale, isTrue);

      final fresh = await context.refreshModel(_modelId);
      expect(fresh.isStale, isFalse);
      expect(fresh.revision, greaterThan(original.revision));
      expect(context.getModelSnapshot(_childId)?.isStale, isTrue);
    });

    test(
      'a read started before a write cannot replace the refreshed entry',
      () async {
        final beforeWrite = Completer<DataModel>();
        final afterWrite = Completer<DataModel>();
        var count = 0;
        final service = _CacheService(
          flat: (_, _) => count++ == 0 ? beforeWrite.future : afterWrite.future,
        );
        final context = DbContext(queryService: service)
          ..registerModelQueries([
            _read,
            ModelQueryBinding(
              queryId: 208,
              modelId: _modelId,
              invalidatesModelIds: {_modelId},
            ),
          ]);
        final seen = <ModelCacheSnapshot>[];
        final subscription = _subscribe(context, 'catalog', seen.add);
        addTearDown(subscription.close);

        final stale = _settleRetiredRefresh(context.refreshModel(_modelId));
        context.markQueryWritten(208);
        final fresh = context.refreshModel(_modelId);
        afterWrite.complete(_model(_modelId, [2]));
        final saved = await fresh;
        beforeWrite.complete(_model(_modelId, [1]));
        await stale;

        expect(service.flatCalls, [207, 207]);
        expect(context.getModelSnapshot(_modelId), same(saved));
        expect(seen, [saved]);
      },
    );
  });
}

ModelCacheSubscription _subscribe(
  DbContext context,
  String instanceId,
  void Function(ModelCacheSnapshot) onSnapshot, {
  int modelId = _modelId,
  String dataSource = 'records',
}) => context.subscribeModel(
  modelId: modelId,
  uxId: 'modelx',
  instanceId: instanceId,
  dataSource: dataSource,
  onChanged: (snapshot) {
    if (snapshot != null) onSnapshot(snapshot);
  },
);

Future<void> _settleRetiredRefresh(Future<ModelCacheSnapshot> refresh) =>
    refresh.then<void>(
      (_) {},
      onError: (Object error, StackTrace _) {
        expect(error, isA<StateError>());
      },
    );

DataModel _model(int modelId, List<int> ids) => DataModel(
  data: [
    for (final id in ids) [id],
  ],
  meta: [
    Metadata(i: modelId, c: 'model', n: 'Model', t: 310000, p: 0, dt: 0),
    Metadata(i: 1, c: 'i', n: 'ID', t: 400000, p: modelId, dt: 2),
  ],
);

class _CacheService implements IQueryService {
  _CacheService({this.flat, this.composed});

  final Future<DataModel> Function(int, Map<String, dynamic>)? flat;
  final Future<List<DataModel>> Function(int, Map<String, dynamic>)? composed;
  final flatCalls = <int>[];
  final composedCalls = <int>[];

  @override
  Future<DataModel> executeQuery(int queryId, Map<String, dynamic> params) {
    if (queryId != 208 && !params.containsKey('i')) {
      expect(
        params,
        isEmpty,
        reason: 'a registered refresh uses the flat request',
      );
    }
    flatCalls.add(queryId);
    return flat!(queryId, params);
  }

  @override
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) {
    expect(params, isEmpty);
    composedCalls.add(queryId);
    return composed!(queryId, params);
  }

  @override
  Future<({DataModel model, Pagination? pagination})> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) => throw UnimplementedError();
}
