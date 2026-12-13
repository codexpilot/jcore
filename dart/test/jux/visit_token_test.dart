import 'package:test/test.dart';
import 'package:jcore/jux.dart';

void main() {
  group('VisitToken', () {
    test('generate creates unique tokens', () {
      final t1 = VisitToken.generate();
      final t2 = VisitToken.generate();
      final t3 = VisitToken.generate();

      expect(t1, isNot(equals(t2)));
      expect(t2, isNot(equals(t3)));
      expect(t1, isNot(equals(t3)));
    });

    test('generate creates sequential values', () {
      final tokens = List.generate(10, (_) => VisitToken.generate());
      final values = tokens.map((t) => t.value).toList();

      // Values should be sequential (allowing for other tests running)
      for (var i = 1; i < values.length; i++) {
        expect(values[i], greaterThan(values[i - 1]));
      }
    });

    test('equality works for same token', () {
      final t1 = VisitToken.generate();
      final t2 = t1; // Same instance

      expect(t1, equals(t2));
      expect(t1.hashCode, equals(t2.hashCode));
    });

    test('inequality works for different tokens', () {
      final t1 = VisitToken.generate();
      final t2 = VisitToken.generate();

      expect(t1, isNot(equals(t2)));
    });

    test('toString includes value', () {
      final token = VisitToken.generate();
      expect(token.toString(), contains('VisitToken'));
      expect(token.toString(), contains(token.value.toString()));
    });

    test('token used in map keys', () {
      final t1 = VisitToken.generate();
      final t2 = VisitToken.generate();

      final map = {
        t1: 'first',
        t2: 'second',
      };

      expect(map[t1], equals('first'));
      expect(map[t2], equals('second'));
    });

    test('token used in set membership', () {
      final t1 = VisitToken.generate();
      final t2 = VisitToken.generate();

      final set = {t1};

      expect(set.contains(t1), isTrue);
      expect(set.contains(t2), isFalse);
    });
  });

  group('VisitToken - Stale Detection', () {
    test('simulated controller rejects stale visit', () {
      // Simulate SurfaceController behavior
      var currentVisit = VisitToken.generate();

      // Start edit on record 42
      final visit1 = currentVisit;

      // Navigate to record 43, renew visit
      currentVisit = VisitToken.generate();
      final visit2 = currentVisit;

      // Check visit tokens
      expect(visit1, isNot(equals(visit2)));

      // Simulate field update with stale visit
      final isStale = visit1 != currentVisit;
      expect(isStale, isTrue);

      // Simulate field update with current visit
      final isCurrent = visit2 == currentVisit;
      expect(isCurrent, isTrue);
    });

    test('visit token isolation across multiple edits', () {
      final visits = <VisitToken>[];

      // Simulate editing 5 records
      for (var i = 0; i < 5; i++) {
        final visit = VisitToken.generate();
        visits.add(visit);
      }

      // All visits unique
      expect(visits.toSet().length, equals(5));

      // Earlier visits would be rejected against latest
      final currentVisit = visits.last;
      for (var i = 0; i < visits.length - 1; i++) {
        expect(visits[i] != currentVisit, isTrue);
      }
    });
  });
}
