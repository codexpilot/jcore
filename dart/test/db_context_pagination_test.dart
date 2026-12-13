import 'dart:async';

import 'package:jcore/data.dart';
import 'package:jcore/models.dart';
import 'package:test/test.dart';

void main() {
  test('concurrent pages keep their own rows and pagination', () async {
    final firstPage = Completer<PagedQueryResult>();
    final secondPage = Completer<PagedQueryResult>();
    final service = _PageService([firstPage.future, secondPage.future]);
    final db = _context(service);
    final subscriber = db.subscribeModel(
      modelId: 104,
      uxId: 'modelx',
      instanceId: 'catalog',
      dataSource: 'records',
      onChanged: (_) {},
    );
    addTearDown(subscriber.close);
    final snapshot = await db.refreshModel(104);

    final first = db.executePagedQuery(queryId: 208, op: {'offset': 0});
    final duplicate = db.executePagedQuery(queryId: 208, op: {'offset': 0});
    final second = db.executePagedQuery(queryId: 208, op: {'offset': 10});

    secondPage.complete(_page(10, 11));
    firstPage.complete(_page(0, 1));
    final (model: firstModel, pagination: firstPagination) = await first;
    final (model: secondModel, pagination: secondPagination) = await second;

    expect(firstModel.fieldByCode('i', 0), 1);
    expect(firstPagination?.offset, 0);
    expect(secondModel.fieldByCode('i', 0), 11);
    expect(secondPagination?.offset, 10);
    expect(await duplicate, (model: firstModel, pagination: firstPagination));
    expect(service.requests.map((request) => request.$1), [208, 208]);
    expect(service.requests.map((request) => request.$2), [
      {
        'op': [
          {'offset': 0},
        ],
        'data': [],
      },
      {
        'op': [
          {'offset': 10},
        ],
        'data': [],
      },
    ]);
    expect(db.getModelSnapshot(104), same(snapshot));
    expect(db.getCachedModel(104)?.fieldByCode('i', 0), 999);
  });

  test('does not share a paged future with a flat request', () async {
    final page = Completer<PagedQueryResult>();
    final db = _context(_PageService([page.future]));

    final paged = db.executePagedQuery(queryId: 208, op: {'offset': 0});
    final flat = db.executeQuery(queryId: 208, op: {'offset': 0});
    page.complete(_page(0, 1));

    expect((await paged).model.fieldByCode('i', 0), 1);
    expect((await flat).fieldByCode('i', 0), 999);
  });

  test('rejects invalid paged read arguments before dispatch', () async {
    final service = _PageService([]);
    final db = _context(service);

    await expectLater(db.executePagedQuery(queryId: 207), throwsArgumentError);
    await expectLater(db.executePagedQuery(queryId: 208), throwsArgumentError);
    await expectLater(db.executePagedQuery(queryId: 209), throwsArgumentError);
    await expectLater(db.executePagedQuery(queryId: 999), throwsArgumentError);
    expect(service.requests, isEmpty);
  });

  test('rejects a page completed after the transport is replaced', () async {
    final old = Completer<PagedQueryResult>();
    final db = _context(_PageService([old.future]));

    final pending = db.executePagedQuery(queryId: 208, op: {'offset': 0});
    final assertion = expectLater(pending, throwsStateError);
    db.setQueryService(_PageService([Future.value(_page(0, 5))]));
    final current = await db.executePagedQuery(queryId: 208, op: {'offset': 0});
    old.complete(_page(0, 1));

    await assertion;
    expect(current.model.fieldByCode('i', 0), 5);
  });
}

DbContext _context(IQueryService service) =>
    DbContext(queryService: service)..activate(
      models: [],
      types: [],
      fields: [],
      queries: [
        _query(207),
        _query(208, paged: true),
        _query(209, paged: true, qtx: 520001),
      ],
      params: [
        ParamX(
          i: 1,
          d: 0,
          e: 1,
          a: 1,
          dxi: 1,
          f: 0,
          qxi: 208,
          n: 'Offset',
          c: 'offset',
          dt: 2,
          req: true,
        ),
      ],
    );

QueryX _query(int id, {bool paged = false, int qtx = 520000}) => QueryX(
  i: id,
  d: 0,
  e: 1,
  a: 1,
  dxi: 1,
  n: 'Test operation',
  f: 0,
  c: 'query$id',
  modelId: 104,
  qtx: qtx,
  isPaged: paged,
);

DataModel _model(int id) => DataModel(
  data: [
    [id],
  ],
  meta: [
    Metadata(i: 104, c: 'modelx', n: 'ModelX', t: 310000, p: 0, dt: 0),
    Metadata(i: 1, c: 'i', n: 'ID', t: 400000, p: 104, dt: 2),
  ],
);

PagedQueryResult _page(int offset, int id) =>
    (model: _model(id), pagination: Pagination(limit: 10, offset: offset));

class _PageService implements IQueryService {
  _PageService(this.pages);

  final List<Future<PagedQueryResult>> pages;
  final requests = <(int, Map<String, dynamic>)>[];

  @override
  Future<PagedQueryResult> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) {
    requests.add((queryId, params));
    return pages[requests.length - 1];
  }

  @override
  Future<DataModel> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async => _model(999);

  @override
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async => throw UnsupportedError('Composed results are unavailable.');
}
