import 'dart:async';

import 'package:test/test.dart';
import 'package:jcore/jux.dart';
import 'package:jcore/data.dart';

void main() {
  group('SurfaceController - Basic Structure', () {
    test('constructor initializes with required dependencies', () {
      final router = StateRouter();
      final handle = router.register('test.surface', {});
      final dbContext = DbContext();

      final controller = SurfaceController(
        router: router,
        handle: handle,
        dbContext: dbContext,
        modelId: 104,
      );

      expect(controller.currentVisit, isNull);
      expect(controller.draftRevision, equals(0));
      expect(controller.hasChanges, isFalse);
      expect(controller.isSaving, isFalse);
    });

    test('dispose releases resources', () {
      final router = StateRouter();
      final handle = router.register('test.surface', {});

      final controller = SurfaceController(
        router: router,
        handle: handle,
        dbContext: DbContext(),
        modelId: 104,
      );

      controller.dispose();

      // Handle should be invalid after dispose
      expect(() => router.read(handle), throwsStateError);
    });
  });

  group('SurfaceController - Panel Navigation', () {
    test('navigateToPanel adds to history', () {
      final router = StateRouter();
      final handle = router.register('test.surface', {});

      final controller = SurfaceController(
        router: router,
        handle: handle,
        dbContext: DbContext(),
        modelId: 104,
      );

      final notifications = <Map<String, dynamic>>[];
      router.enroll<Map>(handle, (changes) {
        notifications.add(Map<String, dynamic>.from(changes));
      });

      controller.navigateToPanel('collection');
      controller.navigateToPanel('inspection');

      expect(
        notifications.where((n) => n['activePanel'] != null).length,
        greaterThanOrEqualTo(2),
      );
    });

    test('activating a focused Panel does not change navigation history', () {
      final router = StateRouter();
      final handle = router.register('test.surface', {});
      final controller = SurfaceController(
        router: router,
        handle: handle,
        dbContext: DbContext(),
        modelId: 104,
      );

      final initial = controller.activePanel;
      controller.navigateToPanel('inspection');
      final history = controller.recentPanels;
      controller.activatePanel('related');

      expect(controller.activePanel, 'related');
      expect(controller.recentPanels, history);
      expect(controller.canGoBack, isTrue);

      expect(controller.goBack(), isTrue);
      expect(controller.activePanel, initial);
    });

    test('goBack returns true when history exists', () {
      final router = StateRouter();
      final handle = router.register('test.surface', {});

      final controller = SurfaceController(
        router: router,
        handle: handle,
        dbContext: DbContext(),
        modelId: 104,
      );

      controller.navigateToPanel('panel1');
      controller.navigateToPanel('panel2');

      final result = controller.goBack();
      expect(result, isTrue);
    });

    test('goBack returns false when no history', () {
      final router = StateRouter();
      final handle = router.register('test.surface', {});

      final controller = SurfaceController(
        router: router,
        handle: handle,
        dbContext: DbContext(),
        modelId: 104,
      );

      final result = controller.goBack();
      expect(result, isFalse);
    });
  });

  group('SurfaceController - RecordX Integration', () {
    test('RecordX isDirty reflects edited state', () {
      final record = RecordX(
        modelId: 104,
        recordId: 42,
        schemaVersion: 1,
        recordVersion: 1,
      );

      expect(record.isDirty, isFalse);

      record.setField('n', 'Test Name');
      expect(record.isDirty, isTrue);
    });

    test('RecordX setField stores value', () {
      final record = RecordX(
        modelId: 104,
        recordId: 42,
        schemaVersion: 1,
        recordVersion: 1,
      );

      record.setField('n', 'Alice');
      expect(record.getField('n'), equals('Alice'));

      record.setField('n', 'Bob');
      expect(record.getField('n'), equals('Bob'));
    });

    test('RecordX toJson produces sparse update', () {
      final record = RecordX(
        modelId: 104,
        recordId: 42,
        schemaVersion: 1,
        recordVersion: 5,
      );

      record.setField('n', 'Updated');
      record.setField('c', 'code123');

      final json = record.toJson();

      expect(json['i'], equals(42));
      expect(json['v'], equals(5));
      expect(json['n'], equals('Updated'));
      expect(json['c'], equals('code123'));
    });
  });

  group('Retained record Surface', () {
    late StateRouter router;
    late _Queries queries;
    late DbContext db;
    late SurfaceController surface;

    Future<SurfaceController> attach(String path) async {
      final owner = SurfaceController.attached(
        router: router,
        path: path,
        dbContext: db,
        modelId: 104,
        writeQueryId: 208,
        initialPanel: 'collection',
      );
      addTearDown(owner.dispose);
      await owner.initialize('modelx');
      await owner.load();
      return owner;
    }

    setUp(() async {
      router = StateRouter();
      queries = _Queries();
      db = DbContext(queryService: queries)
        ..registerModelQueries([
          ModelQueryBinding(queryId: 207, modelId: 104, refreshesCache: true),
          ModelQueryBinding(
            queryId: 208,
            modelId: 104,
            invalidatesModelIds: {104},
          ),
        ]);
      surface = await attach('modelx');
    });

    test('selection-only observer sees Create and Save once each', () async {
      final ids = <Object?>[];
      final (_, token) = router.enroll<SurfaceController>(
        surface.handle,
        (owner) => ids.add(owner.selectedRecordId),
        interests: {'selectedRecordId'},
      );
      surface.selectRecord(43);
      surface.startCreate();
      surface.updateField('n', 'Created', surface.currentVisit!);
      await surface.save(surface.draftRevision);
      await surface.startEdit();
      surface.updateField('n', 'Renamed', surface.currentVisit!);
      await surface.save(surface.draftRevision);
      expect(ids, [BigInt.from(43), null, BigInt.from(42)]);
      router.unroll(surface.handle, token);
    });

    Future<VisitToken> openEditor() async {
      surface.selectRecord(42);
      surface.navigateToPanel('inspection');
      await surface.startEdit();
      surface.navigateToPanel('form');
      return surface.currentVisit!;
    }

    test(
      'reconcileById adopts fresh data and resolves conflicting sparse edits',
      () async {
        final visit = await openEditor();
        Future<void> publish(DataModel next) async {
          queries.collection = next;
          await surface.load(force: true);
          surface.reconcileSelection();
        }

        await publish(_records('Updated', version: 2));
        expect(surface.currentVisit, visit);
        expect(surface.hasChanges, isFalse);
        expect(surface.draftRecord!['n'], 'Updated');
        surface.updateField('n', 'Local', visit);
        surface.updateField('note', null, visit);
        await publish(
          _records('Remote', code: 'New', note: 'Extra', version: 3),
        );
        expect(surface.draftRecord!['c'], 'New');
        expect(surface.draftRecord!['note'], isNull);
        expect(surface.conflicts['n'], (
          original: 'Updated',
          local: 'Local',
          remote: 'Remote',
        ));
        expect(surface.conflicts['note'], (
          original: 'Hint',
          local: null,
          remote: 'Extra',
        ));
        final stale = surface.conflicts['n']!;
        await publish(
          _records('Later', code: 'New', note: 'Extra', version: 4),
        );
        surface.resolveConflict('n', stale, visit, useRemote: true);
        expect(surface.conflicts['n']!.original, 'Updated');
        await surface.save(surface.draftRevision);
        expect(queries.writes, isEmpty);
        surface.resolveConflict(
          'n',
          surface.conflicts['n']!,
          visit,
          useRemote: true,
        );
        surface.resolveConflict(
          'note',
          surface.conflicts['note']!,
          visit,
          useRemote: false,
        );
        expect(surface.conflicts, isEmpty);
        expect(surface.draftRecord!['n'], 'Later');
        await surface.save(surface.draftRevision);
        expect(queries.writes.single, {
          'i': BigInt.from(42),
          'v': 4,
          'note': null,
        });
      },
    );

    test(
      'converging edits clear conflicts and a retired visit cannot write',
      () async {
        final visit = await openEditor();
        surface.updateField('n', 'Local', visit);
        queries.collection = _records('Other');
        await surface.load(force: true);
        surface.reconcileSelection();
        expect(surface.conflicts, isNotEmpty);
        queries.collection = _records('Local');
        await surface.load(force: true);
        surface.reconcileSelection();
        expect(surface.conflicts, isEmpty);
        expect(surface.hasChanges, isFalse);
        surface.retireSelection(surface.selectedRecordId!);
        surface.updateField('n', 'Late', visit);
        expect(surface.selectedRecordId, isNull);
        expect(surface.currentVisit, isNull);
        expect(surface.draftRecord, isNull);
      },
    );

    test(
      'failed write still reconciles a newer authorized publication',
      () async {
        final visit = await openEditor();
        surface.updateField('n', 'Local', visit);
        final write = queries.delayWrite = Completer<DataModel>();
        final pending = surface.save(surface.draftRevision);
        queries.collection = _records('Remote', version: 2);
        await surface.load(force: true);
        surface.reconcileSelection();
        surface.updateField('n', 'Later', visit);
        write.completeError(StateError('Write failed'));
        await pending;
        expect(surface.currentVisit, visit);
        expect(surface.conflicts['n'], (
          original: 'Original',
          local: 'Later',
          remote: 'Remote',
        ));
        await surface.save(surface.draftRevision);
        expect(queries.writes, hasLength(1));
      },
    );

    test(
      'typed registration retains selection and draft across observers',
      () async {
        final updates = <SurfaceController>[];
        final (initial, token) = router.enroll<SurfaceController>(
          surface.handle,
          updates.add,
        );
        expect(initial, same(surface));
        expect(initial.activePanel, 'collection');
        expect(initial.goBack(), isFalse);
        final visit = await openEditor();
        expect(updates.last, same(surface));
        router.unroll(surface.handle, token);
        final count = updates.length;
        surface.updateField('n', 'Beta', visit);
        expect(updates, hasLength(count));
        final (restored, _) = router.enroll<SurfaceController>(
          surface.handle,
          (_) {},
        );
        expect(restored.activePanel, 'form');
        expect(restored.draftRecord!['n'], 'Beta');
        expect(restored.draftRecord, same(restored.draftRecord));
        expect(restored.selectedRecord!['n'], 'Original');
        expect(
          () => restored.draftRecord!['n'] = 'mutated',
          throwsUnsupportedError,
        );
        expect(queries.reads, 1);
      },
    );

    test('two destinations share reads, retain independent drafts and release the last subscription', () async {
      final mirror = await attach('modelx_alt');
      expect(db.modelConsumers(104), hasLength(2));
      expect(queries.reads, 1);
      expect(mirror.records, same(surface.records));
      final visit = await openEditor();
      surface.updateField('n', 'First draft', visit);
      mirror.selectRecord(43);
      await mirror.startEdit();
      mirror.updateField('n', 'Second draft', mirror.currentVisit!);
      final read = queries.delayRead = Completer<DataModel>();
      final first = surface.load(force: true);
      final second = mirror.load(force: true);
      expect(queries.reads, 2);
      read.complete(_records('Refreshed'));
      await Future.wait([first, second]);
      expect(surface.records, same(mirror.records));
      expect(surface.selectedRecord!['n'], 'Refreshed');
      expect(surface.draftRecord!['n'], 'First draft');
      expect(mirror.draftRecord!['n'], 'Second draft');
      expect(mirror.selectedRecord!['n'], 'Other');
      surface.dispose();
      expect(db.modelConsumers(104), hasLength(1));
      mirror.dispose();
      expect(db.getModelSnapshot(104), isNull);
      expect(router.lookup('modelx_alt'), isNull);
    });

    test('closing and reopening rejects the previous publication', () async {
      final read = queries.delayRead = Completer<DataModel>();
      final pending = surface.load(force: true);
      surface.dispose();
      final replacement = await attach('modelx');
      read.complete(_records('Stale'));
      await pending;
      expect(replacement.records.first['n'], 'Original');
      expect(replacement.loadError, isNull);
      expect(queries.reads, 3);
    });

    test(
      'replays edits, clears and reversions made after submission exactly once',
      () async {
        final visit = await openEditor();
        surface.updateField('n', 'Alpha', visit);
        surface.updateField('c', 'Submitted code', visit);
        final write = queries.delayWrite = Completer<DataModel>();
        final pending = surface.save(surface.draftRevision);
        expect(surface.isSaving, isTrue);
        surface.updateField('n', 'Beta', visit);
        surface.updateField('c', 'Old code', visit);
        surface.updateField('note', null, visit);
        await surface.save(surface.draftRevision);
        expect(queries.writes, [
          {'i': BigInt.from(42), 'v': 1, 'n': 'Alpha', 'c': 'Submitted code'},
        ]);
        write.complete(queries.saved);
        await pending;
        expect(surface.currentVisit, visit);
        expect(surface.activePanel, 'form');
        expect(surface.selectedRecord!['n'], 'Alpha');
        expect(surface.draftRecord!['n'], 'Beta');
        expect(surface.draftRecord!['note'], isNull);
        expect(surface.draftRecord!['c'], 'Old code');
        expect(surface.hasChanges, isTrue);
        expect(surface.isSaving, isFalse);
        expect(surface.draftRevision, 5);
        await surface.save(surface.draftRevision);
        expect(queries.writes.last, {
          'i': BigInt.from(42),
          'v': 2,
          'n': 'Beta',
          'c': 'Old code',
          'note': null,
        });
        expect(surface.hasChanges, isFalse);
        expect(surface.activePanel, 'inspection');
        expect(surface.currentVisit, isNull);
        expect(queries.reads, 3);
      },
    );

    test(
      'an insert adopts the returned identity for the next update',
      () async {
        surface.startCreate();
        surface.navigateToPanel('form');
        final visit = surface.currentVisit!;
        surface.updateField('n', 'Alpha', visit);
        final write = queries.delayWrite = Completer<DataModel>();
        final pending = surface.save(surface.draftRevision);
        surface.updateField('n', 'Beta', visit);
        write.complete(queries.saved);
        await pending;
        expect(queries.writes.single, {'i': 0, 'n': 'Alpha'});
        expect(surface.draftRecord!['i'], BigInt.from(42));
        await surface.save(surface.draftRevision);
        expect(queries.writes.last, {
          'i': BigInt.from(42),
          'v': 2,
          'n': 'Beta',
        });
        expect(surface.activePanel, 'collection');
      },
    );

    test(
      'failed writes preserve the latest draft and baseline for retry',
      () async {
        final visit = await openEditor();
        surface.updateField('n', 'Alpha', visit);
        final write = queries.delayWrite = Completer<DataModel>();
        final pending = surface.save(surface.draftRevision);
        surface.updateField('n', 'Beta', visit);
        write.completeError(StateError('offline'));
        await pending;
        expect(surface.saveError, contains('offline'));
        expect(surface.selectedRecord!['n'], 'Original');
        expect(surface.draftRecord!['n'], 'Beta');
        expect(surface.isSaving, isFalse);
        expect(queries.reads, 1);
        await surface.save(surface.draftRevision);
        expect(surface.saveError, isNull);
        expect(queries.writes.last, {
          'i': BigInt.from(42),
          'v': 1,
          'n': 'Beta',
        });
      },
    );

    test(
      'refresh retry after a successful write never resubmits the record',
      () async {
        final visit = await openEditor();
        surface.updateField('n', 'Saved', visit);
        queries.failRead = true;
        await surface.save(surface.draftRevision);
        expect(
          surface.refreshWarning,
          contains('Saved, but the collection could not refresh'),
        );
        expect(surface.activePanel, 'inspection');
        expect(surface.selectedRecord!['n'], 'Saved');
        expect(surface.saveError, isNull);
        expect(surface.draftRecord, isNull);
        surface.goBack();
        expect(surface.loadError, contains('Load failed'));
        await surface.load(force: true);
        expect(surface.loadError, isNull);
        expect(surface.refreshWarning, isNull);
        expect(surface.records.first['n'], 'Saved');
        expect(queries.writes, hasLength(1));
      },
    );

    test('late input and completion cannot replace a new visit at the same revision', () async {
      final visit = await openEditor();
      surface.updateField('n', 'First', visit);
      final write = queries.delayWrite = Completer<DataModel>();
      final pending = surface.save(surface.draftRevision);
      surface.cancelEdit();
      await surface.startEdit();
      final nextVisit = surface.currentVisit!;
      surface.updateField('n', 'Second', nextVisit);
      surface.updateField('n', 'Stale', visit);
      write.complete(queries.saved);
      expect(await pending, isTrue);
      expect(surface.currentVisit, nextVisit);
      expect(surface.draftRevision, 1);
      expect(surface.activePanel, 'form');
      expect(surface.draftRecord!['n'], 'Second');
      expect(surface.isSaving, isFalse);
    });

    test(
      'a failed retired write stops exit without restoring the visit',
      () async {
        final visit = await openEditor();
        surface.updateField('n', 'First', visit);
        final write = queries.delayWrite = Completer<DataModel>();
        final pending = surface.save(surface.draftRevision);
        surface.cancelEdit();
        write.completeError(StateError('offline'));
        expect(await pending, isFalse);
        expect(surface.saveError, isNull);
        expect(surface.currentVisit, isNull);
        expect(surface.draftRecord, isNull);
      },
    );

    test('session retirement invalidates in-flight writes', () async {
      final visit = await openEditor();
      surface.updateField('n', 'First', visit);
      final write = queries.delayWrite = Completer<DataModel>();
      final pending = surface.save(surface.draftRevision);
      db.clear();
      write.complete(queries.saved);
      await pending;
      expect(surface.draftRecord, isNull);
      expect(surface.selectedRecord, isNull);
      expect(surface.activePanel, 'collection');
      expect(surface.saveError, isNull);
      expect(surface.records, isEmpty);
    });
  });

  group('P1 - D13A Schema Change and D18A Exit Coordination', () {
    late StateRouter router;
    late _Queries queries;
    late DbContext db;
    late SurfaceController surface;

    Future<VisitToken> openEditor() async {
      surface.selectRecord(42);
      surface.navigateToPanel('inspection');
      await surface.startEdit();
      surface.navigateToPanel('form');
      return surface.currentVisit!;
    }

    setUp(() async {
      router = StateRouter();
      queries = _Queries();
      db = DbContext(queryService: queries)
        ..registerModelQueries([
          ModelQueryBinding(queryId: 207, modelId: 104, refreshesCache: true),
          ModelQueryBinding(
            queryId: 208,
            modelId: 104,
            invalidatesModelIds: {104},
          ),
        ]);
      surface = SurfaceController.attached(
        router: router,
        path: 'modelx',
        dbContext: db,
        modelId: 104,
        writeQueryId: 208,
        initialPanel: 'collection',
      );
      addTearDown(surface.dispose);
      await surface.initialize('modelx');
      await surface.load();
    });

    test('Test 1: Automatic refresh conflict without manual reconciliation',
        () async {
      final visit = await openEditor();
      expect(surface.selectedRecord?['n'], equals('Original'));
      expect(surface.hasChanges, isFalse);

      // Edit to Local value
      surface.updateField('n', 'Local', visit);
      expect(surface.draftRecord?['n'], equals('Local'));
      expect(surface.hasChanges, isTrue);

      // Change service result to Remote (simulating concurrent edit)
      queries.collection = _records('Remote', version: 2);

      // Refresh WITHOUT calling reconcileSelection() from test
      // The controller should detect the conflict automatically
      await surface.load(force: true);

      // Expected: Conflict should be detected and contain all three values
      expect(surface.conflicts.containsKey('n'), isTrue,
          reason: 'Conflict should be detected on refresh');

      final conflict = surface.conflicts['n'];
      expect(conflict?.original, equals('Original'),
          reason: 'Conflict should preserve original value');
      expect(conflict?.local, equals('Local'),
          reason: 'Conflict should preserve local edit');
      expect(conflict?.remote, equals('Remote'),
          reason: 'Conflict should capture remote value');

      // Save should be blocked until conflict is resolved
      final saveResult = await surface.save(surface.draftRevision);
      expect(saveResult, isFalse,
          reason: 'Save should fail with unresolved conflicts');
      expect(queries.writes.isEmpty, isTrue,
          reason: 'No writes should be sent with conflicts');
    });

    test('Test 2: Structural schema change forces visit end', () async {
      final visit = await openEditor();
      surface.updateField('n', 'Edited Name', visit);
      expect(surface.hasChanges, isTrue);

      // Change schema: modify Name field's DataTypeX
      // The _records helper creates fields without dt parameter
      // We create a new DataModel with dt: 10080 for the 'n' field
      queries.collection = DataModel(
        meta: [
          Metadata(i: 104, c: 'modelx', n: 'ModelX', t: 300000, p: 0),
          Metadata(i: 1, c: 'i', n: 'i', t: 400000, p: 104),
          Metadata(i: 2, c: 'n', n: 'n', t: 400000, p: 104, dt: 10080), // Changed dt
          Metadata(i: 3, c: 'c', n: 'c', t: 400000, p: 104),
          Metadata(i: 4, c: 'note', n: 'note', t: 400000, p: 104),
          Metadata(i: 5, c: 'v', n: 'v', t: 400000, p: 104),
        ],
        data: queries.collection.data, // Keep same data
      );

      // Refresh - should detect schema change
      await surface.load(force: true);

      // Expected: Visit should end immediately
      expect(surface.currentVisit, isNull,
          reason: 'Visit should end on schema change');
      expect(surface.hasChanges, isFalse,
          reason: 'Draft should be cleared on schema change');
      expect(surface.conflicts.isEmpty, isTrue,
          reason: 'Conflicts should be cleared on schema change');
      expect(surface.draftRecord, isNull,
          reason: 'Draft should be null after schema change');
    });

    test('Test 3: Save tracks write completion separately from draft lifetime',
        () async {
      final visit = await openEditor();
      surface.updateField('n', 'Edited', visit);

      // Start Save with delayed completion
      final writeCompleter = queries.delayWrite = Completer<DataModel>();
      final saveOperation = surface.save(surface.draftRevision);

      // Allow save to start
      await Future<void>.delayed(Duration.zero);
      expect(surface.isSaving, isTrue);

      // For now, verify that isSaving tracks the write state
      // The full close() coordination will be tested when D18A is implemented
      expect(surface.isSaving, isTrue,
          reason: 'isSaving should be true during write');

      // Complete the write
      writeCompleter.complete(queries.saved);
      await saveOperation;

      expect(surface.isSaving, isFalse,
          reason: 'isSaving should be false after write completes');
    });

    test('Test 4 (D18A): pendingWrite tracks write independently of draft state',
        () async {
      final visit = await openEditor();
      surface.updateField('n', 'Edited', visit);

      // Start Save with delayed completion (no edits during save)
      final writeCompleter = queries.delayWrite = Completer<DataModel>();
      final saveOperation = surface.save(surface.draftRevision);

      // Allow save to start
      await Future<void>.delayed(Duration.zero);
      expect(surface.isSaving, isTrue);
      expect(surface.pendingWrite, isNotNull,
          reason: 'pendingWrite should be set when save starts');

      // Complete the write successfully
      // The save() method will internally call _clearDraft() (line 1103)
      // but pendingWrite must remain set until the write fully completes
      writeCompleter.complete(queries.saved);
      await saveOperation;

      // After save completes, both isSaving and pendingWrite should be cleared
      expect(surface.isSaving, isFalse,
          reason: 'isSaving should be false after write completes');
      expect(surface.pendingWrite, isNull,
          reason: 'pendingWrite should be null after write completes');
      
      // Verify save succeeded
      expect(surface.saveError, isNull);
      expect(surface.currentVisit, isNull,
          reason: 'Visit ends after successful save with no edits during save');
    });

    test('Test 5 (D18A): Failed write completes pendingWrite', () async {
      final visit = await openEditor();
      surface.updateField('n', 'Edited', visit);

      // Start Save with delayed failure
      final writeCompleter = queries.delayWrite = Completer<DataModel>();
      final saveOperation = surface.save(surface.draftRevision);

      await Future<void>.delayed(Duration.zero);
      expect(surface.pendingWrite, isNotNull,
          reason: 'pendingWrite should be set when save starts');

      // Fail the write
      writeCompleter.completeError(StateError('Write failed'));
      
      // Wait for save to handle the error
      await saveOperation;

      // pendingWrite should be cleared even on failure
      expect(surface.pendingWrite, isNull,
          reason: 'pendingWrite must be cleared after write fails');
      expect(surface.isSaving, isFalse);
      expect(surface.saveError, contains('Write failed'));
    });



  });

}

DataModel _records(
  String name, {
  String code = 'Old code',
  String? note = 'Hint',
  int version = 1,
  bool single = false,
}) => DataModel(
  meta: [
    Metadata(i: 104, c: 'modelx', n: 'ModelX', t: 300000, p: 0),
    for (final (index, code) in ['i', 'n', 'c', 'note', 'v'].indexed)
      Metadata(i: index + 1, c: code, n: code, t: 400000, p: 104),
  ],
  data: [
    [BigInt.from(42), name, code, note, version],
    if (!single) [BigInt.from(43), 'Other', '', null, 1],
  ],
);

class _Queries implements IQueryService {
  int reads = 0;
  final writes = <Map<String, dynamic>>[];
  bool failRead = false;
  Completer<DataModel>? delayRead;
  Completer<DataModel>? delayWrite;
  DataModel collection = _records('Original');
  late DataModel saved;

  @override
  Future<DataModel> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  ) async {
    if (queryId == 207) {
      reads++;
      if (failRead) {
        failRead = false;
        throw StateError('offline');
      }
      final read = delayRead;
      delayRead = null;
      if (read != null) return read.future;
      return collection;
    }
    if (queryId != 208) throw StateError('Unexpected query $queryId');
    writes.add(params);
    final next = {...collection.rowsByCode.first, ...params};
    final version = (next['v'] as int) + 1;
    collection = _records(
      next['n'],
      code: next['c'],
      note: next['note'],
      version: version,
    );
    saved = DataModel(meta: collection.meta, data: [collection.data.first]);
    final write = delayWrite;
    delayWrite = null;
    if (write != null) return write.future;
    return saved;
  }

  @override
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) => throw UnimplementedError();

  @override
  Future<PagedQueryResult> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  ) => throw UnimplementedError();
}
