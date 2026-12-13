import 'package:test/test.dart';
import 'package:jcore/jux.dart';

void main() {
  group('StateHandle', () {
    test('encode preserves slot and generation', () {
      final handle = StateHandle.encode(12345, 42);
      expect(handle.slot, equals(12345));
      expect(handle.generation, equals(42));
    });

    test('encode rejects negative slot', () {
      expect(() => StateHandle.encode(-1, 0), throwsA(isA<ArgumentError>()));
    });

    test('encode rejects slot above max (16,777,215)', () {
      expect(
        () => StateHandle.encode(16777216, 0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('encode rejects negative generation', () {
      expect(() => StateHandle.encode(0, -1), throwsA(isA<ArgumentError>()));
    });

    test('encode rejects generation above max (255)', () {
      expect(() => StateHandle.encode(0, 256), throwsA(isA<ArgumentError>()));
    });

    test('two handles with same slot and generation are equal', () {
      final h1 = StateHandle.encode(100, 5);
      final h2 = StateHandle.encode(100, 5);
      expect(h1, equals(h2));
      expect(h1.hashCode, equals(h2.hashCode));
    });

    test('two handles with different slots are not equal', () {
      final h1 = StateHandle.encode(100, 5);
      final h2 = StateHandle.encode(101, 5);
      expect(h1, isNot(equals(h2)));
    });

    test('two handles with different generations are not equal', () {
      final h1 = StateHandle.encode(100, 5);
      final h2 = StateHandle.encode(100, 6);
      expect(h1, isNot(equals(h2)));
    });

    test('toString includes slot and generation', () {
      final handle = StateHandle.encode(42, 7);
      expect(handle.toString(), equals('StateHandle(slot: 42, gen: 7)'));
    });
  });

  test(
    'targeted observers can unroll during publication and stale actions stop',
    () {
      final router = StateRouter();
      final owner = Object();
      final target = router.register('app.model', owner);
      final events = <String>[];
      late int token;
      router.enroll<Object>(target, (_) {
        events.add('name');
        router.unroll(target, token);
      }, interests: {'field.n'});
      final (_, second) = router.enroll<Object>(
        target,
        (_) => events.add('retired'),
      );
      token = second;
      router.enroll<Object>(
        target,
        (_) => events.add('code'),
        interests: {'field.c'},
      );
      router.notify(target, owner, fields: {'field.n'});
      router.notify(target, owner, fields: {'field.c'});
      router.release(target);
      final next = router.register('app.model', Object());
      router.dispatch<Object>(target, (_) => events.add('late'));
      router.dispatch<Object>(next, (_) => events.add('new'));
      expect(events, ['name', 'code', 'new']);
    },
  );

  test(
    'a matching slot and generation from another scope cannot act or release',
    () {
      final first = StateRouter();
      final second = StateRouter();
      final old = first.register('app.model', 'first');
      final current = second.register('app.model', 'second');
      expect(old.value, current.value);
      final events = <String>[];
      final (_, token) = second.enroll<String>(current, events.add);
      second.unroll(old, token);
      second.release(old);
      second.dispatch<String>(old, events.add);
      expect(() => second.read<String>(old), throwsStateError);
      second.notify(current, 'live');
      expect(events, ['live']);
      expect(second.read<String>(second.lookup('app.model')!), 'second');
    },
  );

  group('StateRouter - Registration', () {
    test('register and read state owner', () {
      final router = StateRouter();
      final owner = {'value': 42};

      final handle = router.register('test.path', owner);
      final retrieved = router.read<Map<String, dynamic>>(handle);

      expect(identical(retrieved, owner), isTrue);
    });

    test('register returns handle with generation 1', () {
      final router = StateRouter();
      final handle = router.register('test', {});

      expect(handle.slot, equals(0));
      expect(handle.generation, equals(1));
    });

    test('register multiple paths uses sequential slots', () {
      final router = StateRouter();

      final h1 = router.register('path1', {});
      final h2 = router.register('path2', {});
      final h3 = router.register('path3', {});

      expect(h1.slot, equals(0));
      expect(h2.slot, equals(1));
      expect(h3.slot, equals(2));
    });

    test('cannot register same path twice', () {
      final router = StateRouter();
      router.register('test.path', {});

      expect(
        () => router.register('test.path', {}),
        throwsA(isA<StateError>()),
      );
    });

    test('lookup returns handle for registered path', () {
      final router = StateRouter();
      final handle = router.register('test.path', {});

      expect(router.lookup('test.path'), equals(handle));
    });

    test('lookup returns null for unregistered path', () {
      final router = StateRouter();
      expect(router.lookup('nonexistent'), isNull);
    });
  });

  group('StateRouter - Release and Slot Reuse', () {
    test('release invalidates handle', () {
      final router = StateRouter();
      final handle = router.register('test', {});

      router.release(handle);

      expect(() => router.read(handle), throwsA(isA<StateError>()));
    });

    test('release removes path from registry', () {
      final router = StateRouter();
      final handle = router.register('test.path', {});

      router.release(handle);

      expect(router.lookup('test.path'), isNull);
    });

    test('release is idempotent', () {
      final router = StateRouter();
      final handle = router.register('test', {});

      router.release(handle);
      router.release(handle); // Should not throw

      expect(() => router.read(handle), throwsA(isA<StateError>()));
    });

    test('slot reuse with incremented generation', () {
      final router = StateRouter();

      final h1 = router.register('path1', {'a': 1});
      expect(h1.slot, equals(0));
      expect(h1.generation, equals(1));

      router.release(h1);

      final h2 = router.register('path2', {'b': 2});
      expect(h2.slot, equals(0)); // Reused slot
      expect(h2.generation, equals(2)); // Incremented generation

      // Old handle rejected
      expect(() => router.read(h1), throwsA(isA<StateError>()));

      // New handle works
      expect(router.read<Map>(h2), equals({'b': 2}));
    });

    test('slot reuse across 10 cycles', () {
      final router = StateRouter();
      final handles = <StateHandle>[];

      for (var i = 0; i < 10; i++) {
        final handle = router.register('path$i', {'cycle': i});
        handles.add(handle);

        // Verify current handle works
        expect(router.read<Map>(handle)['cycle'], equals(i));

        // Verify all previous handles are stale
        for (var j = 0; j < i; j++) {
          expect(() => router.read(handles[j]), throwsA(isA<StateError>()));
        }

        router.release(handle);
      }

      // All handles share same slot
      expect(handles.map((h) => h.slot).toSet().length, equals(1));

      // All have different generations
      expect(handles.map((h) => h.generation).toSet().length, equals(10));
    });

    test('exhausted slot retires without interrupting registration', () {
      final router = StateRouter();

      // Use slot 255 times
      for (var i = 0; i < 255; i++) {
        final handle = router.register('path$i', {});
        router.release(handle);
      }

      expect(router.register('path256', {}).slot, 1);
      expect(
        () => router.read<Object>(StateHandle.encode(0, 1)),
        throwsStateError,
      );
    });
  });

  group('StateRouter - Enroll and Notify', () {
    test('enroll returns initial state and token', () {
      final router = StateRouter();
      final owner = {'count': 0};
      final handle = router.register('test', owner);

      final (initialState, token) = router.enroll<Map>(handle, (_) {});

      expect(identical(initialState, owner), isTrue);
      expect(token, isA<int>());
    });

    test('enroll and notify observer', () {
      final router = StateRouter();
      final handle = router.register('test', {'count': 0});

      final received = <Map>[];
      router.enroll<Map>(handle, (state) {
        received.add(state);
      });

      router.notify(handle, {'count': 1});
      router.notify(handle, {'count': 2});

      expect(received, hasLength(2));
      expect(received[0], equals({'count': 1}));
      expect(received[1], equals({'count': 2}));
    });

    test('multiple observers receive same notification', () {
      final router = StateRouter();
      final handle = router.register('test', {});

      final received1 = <int>[];
      final received2 = <int>[];

      router.enroll<Map>(handle, (s) => received1.add(s['v'] as int));
      router.enroll<Map>(handle, (s) => received2.add(s['v'] as int));

      router.notify(handle, {'v': 42});

      expect(received1, equals([42]));
      expect(received2, equals([42]));
    });

    test('unroll stops notifications', () {
      final router = StateRouter();
      final handle = router.register('test', {});

      final received = <int>[];
      final (_, token) = router.enroll<Map>(handle, (state) {
        received.add(state['value'] as int);
      });

      router.notify(handle, {'value': 1});
      router.unroll(handle, token);
      router.notify(handle, {'value': 2});

      expect(received, equals([1])); // Only first notification
    });

    test('unroll is idempotent', () {
      final router = StateRouter();
      final handle = router.register('test', {});

      final (_, token) = router.enroll<Map>(handle, (_) {});

      router.unroll(handle, token);
      router.unroll(handle, token); // Should not throw

      expect(() => router.notify(handle, {}), returnsNormally);
    });

    test('unroll one observer does not affect others', () {
      final router = StateRouter();
      final handle = router.register('test', {});

      final received1 = <int>[];
      final received2 = <int>[];

      final (_, token1) = router.enroll<Map>(handle, (s) {
        received1.add(s['v'] as int);
      });
      router.enroll<Map>(handle, (s) {
        received2.add(s['v'] as int);
      });

      router.notify(handle, {'v': 1});
      router.unroll(handle, token1);
      router.notify(handle, {'v': 2});

      expect(received1, equals([1])); // Stopped after unroll
      expect(received2, equals([1, 2])); // Still receiving
    });

    test('release removes all observers', () {
      final router = StateRouter();
      final handle = router.register('test', {});

      var callCount = 0;
      router.enroll<Map>(handle, (_) => callCount++);
      router.enroll<Map>(handle, (_) => callCount++);

      router.notify(handle, {});
      expect(callCount, equals(2));

      router.release(handle);

      // Cannot notify after release (handle invalid)
      expect(() => router.notify(handle, {}), throwsA(isA<StateError>()));
    });
  });

  group('StateRouter - Integration', () {
    test('complete lifecycle with multiple observers', () {
      final router = StateRouter();

      // Register
      final handle = router.register('app.workspace.surface', {
        'state': 'initial',
      });

      // Enroll two observers
      final received1 = <String>[];
      final received2 = <String>[];

      final (_, token1) = router.enroll<Map>(handle, (s) {
        received1.add(s['event'] as String);
      });

      router.enroll<Map>(handle, (s) {
        received2.add(s['event'] as String);
      });

      // Notify
      router.notify(handle, {'event': 'update1'});
      router.notify(handle, {'event': 'update2'});

      expect(received1, equals(['update1', 'update2']));
      expect(received2, equals(['update1', 'update2']));

      // Unroll one observer
      router.unroll(handle, token1);
      router.notify(handle, {'event': 'update3'});

      expect(received1, equals(['update1', 'update2'])); // Stopped
      expect(
        received2,
        equals(['update1', 'update2', 'update3']),
      ); // Still receiving

      // Release
      router.release(handle);

      // Verify handle now invalid
      expect(() => router.read(handle), throwsA(isA<StateError>()));
    });

    test('concurrent registration at different paths', () {
      final router = StateRouter();

      final h1 = router.register('app.workspace1', {'id': 1});
      final h2 = router.register('app.workspace2', {'id': 2});
      final h3 = router.register('app.workspace3', {'id': 3});

      expect(router.read<Map>(h1)['id'], equals(1));
      expect(router.read<Map>(h2)['id'], equals(2));
      expect(router.read<Map>(h3)['id'], equals(3));

      router.release(h2);

      expect(router.read<Map>(h1)['id'], equals(1)); // Still valid
      expect(() => router.read(h2), throwsA(isA<StateError>())); // Released
      expect(router.read<Map>(h3)['id'], equals(3)); // Still valid
    });

    test('hierarchical paths are independent', () {
      final router = StateRouter();

      final h1 = router.register('app', {});
      final h2 = router.register('app.workspace', {});
      final h3 = router.register('app.workspace.surface', {});

      // All three paths coexist independently
      expect(router.lookup('app'), equals(h1));
      expect(router.lookup('app.workspace'), equals(h2));
      expect(router.lookup('app.workspace.surface'), equals(h3));

      router.release(h2);

      // Parent and child still valid
      expect(router.read(h1), isNotNull);
      expect(router.read(h3), isNotNull);
    });
  });
}
