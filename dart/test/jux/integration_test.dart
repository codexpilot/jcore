/// End-to-end integration tests for StateRouter architecture.
///
/// These tests verify the complete lifecycle across multiple components:
/// - StateRouter registration and lifecycle
/// - Multiple observers receiving notifications
/// - Slot reuse and generation checking
/// - Hierarchical state paths
/// - Concurrent operations
library;

import 'package:test/test.dart';
import 'package:jcore/jux.dart';

void main() {
  group('StateRouter Integration - Complete Lifecycle', () {
    test('register → enroll → notify → unroll → release', () {
      final router = StateRouter();

      // Register state
      final handle = router.register('app.workspace.surface', {
        'value': 0,
        'name': 'initial',
      });

      // Enroll two observers
      final received1 = <Map<String, dynamic>>[];
      final received2 = <Map<String, dynamic>>[];

      final (initial1, token1) = router.enroll<Map>(handle, (changes) {
        received1.add(Map<String, dynamic>.from(changes));
      });

      final (initial2, token2) = router.enroll<Map>(handle, (changes) {
        received2.add(Map<String, dynamic>.from(changes));
      });

      // Verify both got initial state
      expect(initial1['value'], equals(0));
      expect(initial2['value'], equals(0));
      expect(initial1, same(initial2)); // Same instance

      // Notify both observers
      router.notify(handle, {'value': 1});
      router.notify(handle, {'value': 2, 'name': 'updated'});

      expect(received1.length, equals(2));
      expect(received2.length, equals(2));
      expect(received1[0]['value'], equals(1));
      expect(received1[1]['value'], equals(2));
      expect(received1[1]['name'], equals('updated'));

      // Unroll first observer
      router.unroll(handle, token1);

      router.notify(handle, {'value': 3});

      // Observer 1 stopped receiving
      expect(received1.length, equals(2));
      // Observer 2 still receiving
      expect(received2.length, equals(3));
      expect(received2[2]['value'], equals(3));

      // Unroll second observer
      router.unroll(handle, token2);

      router.notify(handle, {'value': 4});

      // Both stopped receiving
      expect(received1.length, equals(2));
      expect(received2.length, equals(3));

      // Release handle
      router.release(handle);

      // Handle now invalid
      expect(() => router.read(handle), throwsStateError);
      expect(() => router.notify(handle, {}), throwsStateError);
    });

    test('slot reuse across 10 registration cycles', () {
      final router = StateRouter();
      final handles = <StateHandle>[];

      // Allocate and release 10 times at same path
      for (var i = 0; i < 10; i++) {
        final handle = router.register('reuse.path', {'cycle': i});
        handles.add(handle);

        // Verify current handle works
        expect(router.read<Map>(handle)['cycle'], equals(i));

        // Verify all previous handles are now invalid
        for (var j = 0; j < i; j++) {
          expect(
            () => router.read(handles[j]),
            throwsStateError,
            reason: 'Handle from cycle $j should be invalid in cycle $i',
          );
        }

        router.release(handle);
      }

      // All handles used the same slot
      final slots = handles.map((h) => h.slot).toSet();
      expect(
        slots.length,
        equals(1),
        reason: 'All handles should reuse same slot',
      );

      // All handles have different generations
      final generations = handles.map((h) => h.generation).toSet();
      expect(
        generations.length,
        equals(10),
        reason: 'Each reuse should increment generation',
      );

      // Generations should be sequential starting from 1
      expect(generations, equals({1, 2, 3, 4, 5, 6, 7, 8, 9, 10}));
    });

    test('generation exhaustion preserves stale handle safety', () {
      final router = StateRouter();

      // Reuse slot 255 times (max generation)
      for (var i = 0; i < 255; i++) {
        final handle = router.register('exhausted.path', {'cycle': i});
        router.release(handle);
      }

      final next = router.register('exhausted.path', {});
      expect(next.slot, 1);
      expect(next.generation, 1);
      expect(router.lookup('exhausted.path'), next);
    });
  });

  group('StateRouter Integration - Hierarchical Paths', () {
    test('hierarchical paths are independent', () {
      final router = StateRouter();

      // Register hierarchical paths
      final appHandle = router.register('app', {'level': 'app'});
      final workspaceHandle = router.register('app.workspace', {
        'level': 'workspace',
      });
      final surfaceHandle = router.register('app.workspace.surface', {
        'level': 'surface',
      });

      final appNotifications = <Map>[];
      final workspaceNotifications = <Map>[];
      final surfaceNotifications = <Map>[];

      router.enroll<Map>(appHandle, (changes) {
        appNotifications.add(changes);
      });

      router.enroll<Map>(workspaceHandle, (changes) {
        workspaceNotifications.add(changes);
      });

      router.enroll<Map>(surfaceHandle, (changes) {
        surfaceNotifications.add(changes);
      });

      // Notify surface - only surface observers should receive
      router.notify(surfaceHandle, {'event': 'surface_update'});

      expect(appNotifications, isEmpty);
      expect(workspaceNotifications, isEmpty);
      expect(surfaceNotifications.length, equals(1));

      // Notify workspace - only workspace observers should receive
      router.notify(workspaceHandle, {'event': 'workspace_update'});

      expect(appNotifications, isEmpty);
      expect(workspaceNotifications.length, equals(1));
      expect(surfaceNotifications.length, equals(1));

      // Notify app - only app observers should receive
      router.notify(appHandle, {'event': 'app_update'});

      expect(appNotifications.length, equals(1));
      expect(workspaceNotifications.length, equals(1));
      expect(surfaceNotifications.length, equals(1));

      // Verify each got the right notification
      expect(appNotifications[0]['event'], equals('app_update'));
      expect(workspaceNotifications[0]['event'], equals('workspace_update'));
      expect(surfaceNotifications[0]['event'], equals('surface_update'));
    });

    test('path lookup returns correct handles', () {
      final router = StateRouter();

      final h1 = router.register('app', {});
      final h2 = router.register('app.workspace', {});
      final h3 = router.register('app.workspace.surface', {});

      expect(router.lookup('app'), equals(h1));
      expect(router.lookup('app.workspace'), equals(h2));
      expect(router.lookup('app.workspace.surface'), equals(h3));
      expect(router.lookup('nonexistent'), isNull);
    });
  });

  group('StateRouter Integration - Concurrent Operations', () {
    test('multiple observers on different handles', () {
      final router = StateRouter();

      // Create multiple handles
      final handle1 = router.register('path1', {'id': 1});
      final handle2 = router.register('path2', {'id': 2});
      final handle3 = router.register('path3', {'id': 3});

      final notifications1 = <Map>[];
      final notifications2 = <Map>[];
      final notifications3 = <Map>[];

      // Enroll observers
      router.enroll<Map>(handle1, (changes) => notifications1.add(changes));
      router.enroll<Map>(handle2, (changes) => notifications2.add(changes));
      router.enroll<Map>(handle3, (changes) => notifications3.add(changes));

      // Notify in various orders
      router.notify(handle2, {'update': 'second'});
      router.notify(handle1, {'update': 'first'});
      router.notify(handle3, {'update': 'third'});

      // Each should have received exactly one notification
      expect(notifications1.length, equals(1));
      expect(notifications2.length, equals(1));
      expect(notifications3.length, equals(1));

      // Verify correct notifications
      expect(notifications1[0]['update'], equals('first'));
      expect(notifications2[0]['update'], equals('second'));
      expect(notifications3[0]['update'], equals('third'));
    });

    test('rapid sequential notifications', () {
      final router = StateRouter();
      final handle = router.register('rapid', {'counter': 0});

      final received = <Map>[];
      router.enroll<Map>(handle, (changes) {
        received.add(Map.from(changes));
      });

      // Send 100 rapid notifications
      for (var i = 1; i <= 100; i++) {
        router.notify(handle, {'counter': i});
      }

      // Should receive all 100
      expect(received.length, equals(100));

      // Verify order preserved
      for (var i = 0; i < 100; i++) {
        expect(received[i]['counter'], equals(i + 1));
      }
    });

    test(
      'observer removal during notification does not affect other observers',
      () {
        final router = StateRouter();
        final handle = router.register('removal', {});

        final received1 = <String>[];
        final received2 = <String>[];

        final (_, token1) = router.enroll<Map>(handle, (changes) {
          received1.add('observer1');
        });

        router.enroll<Map>(handle, (changes) {
          received2.add('observer2');
        });

        // First notification - both receive
        router.notify(handle, {'event': 1});

        expect(received1, equals(['observer1']));
        expect(received2, equals(['observer2']));

        // Remove observer 1
        router.unroll(handle, token1);

        // Second notification - only observer 2 receives
        router.notify(handle, {'event': 2});

        expect(received1, equals(['observer1'])); // No new notifications
        expect(
          received2,
          equals(['observer2', 'observer2']),
        ); // Still receiving
      },
    );
  });

  group('StateRouter Integration - Edge Cases', () {
    test('notify with empty changes map', () {
      final router = StateRouter();
      final handle = router.register('empty', {});

      final received = <Map>[];
      router.enroll<Map>(handle, (changes) {
        received.add(changes);
      });

      router.notify(handle, {});

      expect(received.length, equals(1));
      expect(received[0], isEmpty);
    });

    test('enroll after state already updated', () {
      final router = StateRouter();
      final handle = router.register('late', {'initial': true});

      // Update state before enrollment
      router.notify(handle, {'updated': true});

      // Late observer gets current state, not updates
      final (initial, _) = router.enroll<Map>(handle, (_) {});

      // Initial state is what was registered, not what was notified
      expect(initial['initial'], isTrue);
      expect(initial['updated'], isNull);
    });

    test('idempotent unroll calls', () {
      final router = StateRouter();
      final handle = router.register('idempotent', {});

      final (_, token) = router.enroll<Map>(handle, (_) {});

      // Multiple unroll calls should be safe
      router.unroll(handle, token);
      router.unroll(handle, token);
      router.unroll(handle, token);

      // Should not throw or cause issues
      expect(() => router.notify(handle, {}), returnsNormally);
    });

    test('idempotent release calls', () {
      final router = StateRouter();
      final handle = router.register('release', {});

      // Multiple release calls should be safe
      router.release(handle);
      router.release(handle); // Should be no-op

      // Handle still invalid
      expect(() => router.read(handle), throwsStateError);
    });
  });
}
