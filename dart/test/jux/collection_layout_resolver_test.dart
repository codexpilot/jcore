import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  group('CollectionLayoutResolver', () {
    late CollectionLayoutResolver resolver;

    setUp(() {
      resolver = const CollectionLayoutResolver();
    });

    test('resolves List mode for narrow width with Auto', () {
      final resolution = resolver.resolveAuto(
        visibleWidth: 300,
        barSpan: 100,
        allowedModes: [1, 2, 3],
      );

      // 300 / 100 = 3 bars, List (1) is max that fits
      expect(resolution.mode, CollectionViewMode.list);
      expect(resolution.minimumBodyWidth, 300);
      expect(resolution.isList, true);
    });

    test('resolves Grid mode for medium width with Auto', () {
      final resolution = resolver.resolveAuto(
        visibleWidth: 500,
        barSpan: 100,
        allowedModes: [1, 2, 3],
      );

      // 500 / 100 = 5 bars, Grid (2) is max that fits
      expect(resolution.mode, CollectionViewMode.grid);
      expect(resolution.minimumBodyWidth, 500);
      expect(resolution.isGrid, true);
      expect(resolution.gridColumns, 5);
    });

    test('resolves Table mode for wide width with Auto', () {
      final resolution = resolver.resolveAuto(
        visibleWidth: 800,
        barSpan: 100,
        allowedModes: [1, 2, 3],
      );

      // 800 / 100 = 8 bars, Table (3) fits
      expect(resolution.mode, CollectionViewMode.table);
      expect(resolution.minimumBodyWidth, 800);
      expect(resolution.isTable, true);
    });

    test('selects minimum mode when nothing fits', () {
      final resolution = resolver.resolveAuto(
        visibleWidth: 50,
        barSpan: 100,
        allowedModes: [1, 2, 3],
      );

      // 50 / 100 = 0 bars, should select minimum (List)
      expect(resolution.mode, CollectionViewMode.list);
      // Minimum body width should be mode * barSpan
      expect(resolution.minimumBodyWidth, 100);
    });

    test('respects allowed modes constraint', () {
      final resolution = resolver.resolveAuto(
        visibleWidth: 500,
        barSpan: 100,
        allowedModes: [1, 3], // Grid not allowed
      );

      // Would prefer Grid (2) but only List (1) fits from allowed
      expect(resolution.mode, CollectionViewMode.list);
    });

    test('applies inherited capacity constraint', () {
      final resolution = resolver.resolveAuto(
        visibleWidth: 800,
        barSpan: 100,
        allowedModes: [1, 2, 3],
        inheritedCapacity: 4,
      );

      // 800 / 100 = 8 bars, but capacity limits to 4
      // Grid (2) is max that fits with capacity 4
      expect(resolution.mode, CollectionViewMode.grid);
    });

    test('calculates grid columns correctly', () {
      var resolution = resolver.resolveAuto(
        visibleWidth: 300,
        barSpan: 100,
        allowedModes: [2], // Grid only
      );

      // 300 / 100 = 3 bars
      expect(resolution.gridColumns, 3);

      resolution = resolver.resolveAuto(
        visibleWidth: 150,
        barSpan: 100,
        allowedModes: [2],
      );

      // 150 / 100 = 1 bar, but minimum is 2 for grid
      expect(resolution.gridColumns, 2);
    });

    test('handles forced mode regardless of width', () {
      final resolution = resolver.resolveForced(
        visibleWidth: 300,
        barSpan: 100,
        allowedModes: [1, 2, 3],
        forcedMode: 3, // Force Table
      );

      // Should use Table even though only 3 bars available
      expect(resolution.mode, CollectionViewMode.table);
      expect(resolution.minimumBodyWidth, 300);
    });

    test('scales minimum width when forced mode exceeds capacity', () {
      final resolution = resolver.resolveForced(
        visibleWidth: 300,
        barSpan: 100,
        allowedModes: [1, 2, 3],
        forcedMode: 3, // Table needs 3 bars
        inheritedCapacity: 2, // But capacity is only 2
      );

      // minimumWidth = max(300, 300 * 3 / 2) = 450
      expect(resolution.minimumBodyWidth, 450);
    });

    test('defers layout for zero width', () {
      final resolution = resolver.resolveAuto(
        visibleWidth: 0,
        barSpan: 100,
        allowedModes: [1, 2, 3],
      );

      // Should return first mode with zero width
      expect(resolution.mode, CollectionViewMode.list);
      expect(resolution.minimumBodyWidth, 0);
    });

    test('validates forced mode is in allowed modes', () {
      expect(
        () => resolver.resolveForced(
          visibleWidth: 300,
          barSpan: 100,
          allowedModes: [1, 2],
          forcedMode: 3, // Not in allowed modes
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('Auto chooses best-fit mode', () {
      // Test various widths to verify best-fit selection
      final testCases = [
        (width: 100.0, expectedMode: 1), // 1 bar -> List
        (width: 250.0, expectedMode: 2), // 2 bars -> Grid
        (width: 350.0, expectedMode: 3), // 3 bars -> Table
        (width: 500.0, expectedMode: 3), // 5 bars -> Table
      ];

      for (final testCase in testCases) {
        final resolution = resolver.resolveAuto(
          visibleWidth: testCase.width,
          barSpan: 100,
          allowedModes: [1, 2, 3],
        );

        expect(
          resolution.mode,
          testCase.expectedMode,
          reason: 'Width ${testCase.width} should select mode ${testCase.expectedMode}',
        );
      }
    });

    test('preserves mode selection when switching between Auto and forced', () {
      // Resolve with Auto, should get Grid
      var resolution = resolver.resolveAuto(
        visibleWidth: 500,
        barSpan: 100,
        allowedModes: [1, 2, 3],
      );
      expect(resolution.mode, CollectionViewMode.grid);

      // Force to same mode
      resolution = resolver.resolveForced(
        visibleWidth: 500,
        barSpan: 100,
        allowedModes: [1, 2, 3],
        forcedMode: CollectionViewMode.grid,
      );
      expect(resolution.mode, CollectionViewMode.grid);
      // minimumBodyWidth should still be calculated correctly
      expect(resolution.minimumBodyWidth, 500);
    });
  });
}
