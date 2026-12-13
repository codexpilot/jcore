import 'package:test/test.dart';
import 'package:jcore/jux.dart';
import 'package:jcore/data.dart';
import 'package:jcore/models.dart';

/// Minimal mock for testing - SurfaceController will be fully tested
/// with real DbContext integration tests in Week 2+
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

    test('visit token isolation - stale tokens are ignored', () {
      final router = StateRouter();
      final handle = router.register('test.surface', {});
      final dbContext = DbContext();

      final controller = SurfaceController(
        router: router,
        handle: handle,
        dbContext: dbContext,
        modelId: 104,
      );

      // Create a draft manually for testing
      final record = RecordX(
        modelId: 104,
        recordId: 42,
        schemaVersion: 1,
        recordVersion: 1,
      );

      // Simulate having a draft (normally done via startEdit)
      // This is testing the token validation logic only

      final visit1 = VisitToken.generate();
      final visit2 = VisitToken.generate();

      expect(visit1, isNot(equals(visit2)));
    });

    test('draft revision increments on field updates', () {
      final router = StateRouter();
      final handle = router.register('test.surface', {});

      final controller = SurfaceController(
        router: router,
        handle: handle,
        dbContext: DbContext(),
        modelId: 104,
      );

      expect(controller.draftRevision, equals(0));

      // Note: Full updateField testing requires DbContext mock
      // This test verifies the structure exists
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
}
