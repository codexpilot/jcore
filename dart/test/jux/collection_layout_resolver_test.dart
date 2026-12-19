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
        barSpan: 160,
        allowedModes: [1, 2, 3],
      );

      // 300 / 160 fits one whole bar
      expect(resolution.mode, CollectionViewMode.list);
      expect(resolution.minimumBodyWidth, 300);
      expect(resolution.isList, true);
    });

    test('resolves Grid mode for medium width with Auto', () {
      final resolution = resolver.resolveAuto(
        visibleWidth: 500,
        barSpan: 200,
        allowedModes: [1, 2, 3],
      );

      // 500 / 200 fits two whole bars
      expect(resolution.mode, CollectionViewMode.grid);
      expect(resolution.minimumBodyWidth, 500);
      expect(resolution.isGrid, true);
      expect(resolution.gridColumns, 2);
      final wide = resolver.resolveForced(
        visibleWidth: 500,
        barSpan: 100,
        allowedModes: [1, 2, 3],
        forcedMode: CollectionViewMode.grid,
      );
      expect(wide.gridColumns, 5);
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
        barSpan: 200,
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
        inheritedCapacity: 2,
      );

      // The inherited two-bar cap takes precedence over the physical width.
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
        (width: 300.0, expectedMode: 3),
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
          reason:
              'Width ${testCase.width} should select mode ${testCase.expectedMode}',
        );
      }
    });

    test('preserves mode selection when switching between Auto and forced', () {
      // Resolve with Auto, should get Grid
      var resolution = resolver.resolveAuto(
        visibleWidth: 500,
        barSpan: 200,
        allowedModes: [1, 2, 3],
      );
      expect(resolution.mode, CollectionViewMode.grid);

      // Force to same mode
      resolution = resolver.resolveForced(
        visibleWidth: 500,
        barSpan: 200,
        allowedModes: [1, 2, 3],
        forcedMode: CollectionViewMode.grid,
      );
      expect(resolution.mode, CollectionViewMode.grid);
      // minimumBodyWidth should still be calculated correctly
      expect(resolution.minimumBodyWidth, 500);
    });

    test(
      'three and four available bars still select Table when Grid is excluded',
      () {
        for (final capacity in [3, 4, 5]) {
          expect(
            resolver
                .resolveAuto(
                  visibleWidth: 500,
                  barSpan: 100,
                  allowedModes: [1, 3],
                  inheritedCapacity: capacity,
                )
                .mode,
            CollectionViewMode.table,
          );
        }
      },
    );

    group('Guide specification cases (Step 6)', () {
      // Test all 11 cases from the guide at lines 122-132
      // Format: (W, B, C, preference, expected mode, expected minWidth)

      test('Case 1: W=120, B=160, Auto → List with scroll', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 120,
          barSpan: 160,
          allowedModes: [1, 2, 3],
        );
        expect(resolution.mode, CollectionViewMode.list);
        expect(resolution.minimumBodyWidth, 160);
      });

      test('Case 2: W=319, B=160, Auto → List', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 319,
          barSpan: 160,
          allowedModes: [1, 2, 3],
        );
        expect(resolution.mode, CollectionViewMode.list);
        expect(resolution.minimumBodyWidth, 319);
      });

      test('Case 3: W=320, B=160, Auto → Grid 2 columns', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 320,
          barSpan: 160,
          allowedModes: [1, 2, 3],
        );
        expect(resolution.mode, CollectionViewMode.grid);
        expect(resolution.gridColumns, 2);
        expect(resolution.minimumBodyWidth, 320);
      });

      test('Case 4: W=479, B=160, Auto → Grid 2 columns', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 479,
          barSpan: 160,
          allowedModes: [1, 2, 3],
        );
        expect(resolution.mode, CollectionViewMode.grid);
        expect(resolution.gridColumns, 2);
        expect(resolution.minimumBodyWidth, 479);
      });

      test('Case 5: W=480, B=160, Auto → Table', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 480,
          barSpan: 160,
          allowedModes: [1, 2, 3],
        );
        expect(resolution.mode, CollectionViewMode.table);
        expect(resolution.minimumBodyWidth, 480);
      });

      test('Case 6: W=480, B=180, Auto → Grid 2 columns', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 480,
          barSpan: 180,
          allowedModes: [1, 2, 3],
        );
        expect(resolution.mode, CollectionViewMode.grid);
        expect(resolution.gridColumns, 2);
        expect(resolution.minimumBodyWidth, 480);
      });

      test('Case 7: W=520, B=160, C=2, Auto → Grid 2 columns', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 520,
          barSpan: 160,
          allowedModes: [1, 2, 3],
          inheritedCapacity: 2,
        );
        expect(resolution.mode, CollectionViewMode.grid);
        expect(resolution.gridColumns, 2);
        expect(resolution.minimumBodyWidth, 520);
      });

      test('Case 8: W=520, B=160, C=2, Table → Table with scroll', () {
        final resolution = resolver.resolveForced(
          visibleWidth: 520,
          barSpan: 160,
          allowedModes: [1, 2, 3],
          forcedMode: CollectionViewMode.table,
          inheritedCapacity: 2,
        );
        expect(resolution.mode, CollectionViewMode.table);
        // width = max(520, 520 * 3 / 2) = 780
        expect(resolution.minimumBodyWidth, 780);
      });

      test('Case 9: W=240, B=160, Grid → Grid 2 columns with scroll', () {
        final resolution = resolver.resolveForced(
          visibleWidth: 240,
          barSpan: 160,
          allowedModes: [1, 2, 3],
          forcedMode: CollectionViewMode.grid,
        );
        expect(resolution.mode, CollectionViewMode.grid);
        expect(resolution.gridColumns, 2);
        // width = max(240, 2 * 160) = 320
        expect(resolution.minimumBodyWidth, 320);
      });

      test('Case 10: W=320, B=160, Table → Table with scroll', () {
        final resolution = resolver.resolveForced(
          visibleWidth: 320,
          barSpan: 160,
          allowedModes: [1, 2, 3],
          forcedMode: CollectionViewMode.table,
        );
        expect(resolution.mode, CollectionViewMode.table);
        // width = max(320, 3 * 160) = 480
        expect(resolution.minimumBodyWidth, 480);
      });

      test('Case 11: W=640, B=160, List → List', () {
        final resolution = resolver.resolveForced(
          visibleWidth: 640,
          barSpan: 160,
          allowedModes: [1, 2, 3],
          forcedMode: CollectionViewMode.list,
        );
        expect(resolution.mode, CollectionViewMode.list);
        expect(resolution.minimumBodyWidth, 640);
      });

      // Additional cases from line 134
      test('Fractional widths: W=319.5, B=160, Auto → List', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 319.5,
          barSpan: 160,
          allowedModes: [1, 2, 3],
        );
        // floor(319.5 / 160) = 1 bar → List
        expect(resolution.mode, CollectionViewMode.list);
        expect(resolution.minimumBodyWidth, 319.5);
      });

      test('Zero capacity: W=480, B=160, C=0, Auto → List', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 480,
          barSpan: 160,
          allowedModes: [1, 2, 3],
          inheritedCapacity: 0,
        );
        // min(3, 0) = 0 bars → select minimum mode (List)
        expect(resolution.mode, CollectionViewMode.list);
      });

      test('Restricted modes [3,1] at 2 bars → List', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 320,
          barSpan: 160,
          allowedModes: [3, 1], // Table and List only
        );
        // 2 bars available, but Table needs 3, so List
        expect(resolution.mode, CollectionViewMode.list);
      });

      test('Single mode [3] at 2 bars → Table with overflow', () {
        final resolution = resolver.resolveAuto(
          visibleWidth: 320,
          barSpan: 160,
          allowedModes: [3], // Table only
        );
        // Only Table allowed, even with 2 bars
        expect(resolution.mode, CollectionViewMode.table);
        // width = max(320, 3 * 160) = 480
        expect(resolution.minimumBodyWidth, 480);
      });
    });
  });
}
