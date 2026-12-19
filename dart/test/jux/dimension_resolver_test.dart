import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  group('DimensionResolver', () {
    late DimensionResolver resolver;
    late DimensionSet tableTypeDimensionSet;

    setUp(() {
      resolver = const DimensionResolver();

      // Create a simplified tableType dimension set for testing
      tableTypeDimensionSet = DimensionSet(
        typexGroup: 4,
        axes: [
          DimensionAxis(
            key: 'sync',
            label: 'Sync scope',
            options: [
              DimensionOption(key: 'S0', label: 'Private'),
              DimensionOption(key: 'S3', label: 'Synced-Native-Main'),
            ],
          ),
          DimensionAxis(
            key: 'format',
            label: 'ID type',
            options: [
              DimensionOption(key: 'integer', label: 'INTEGER'),
              DimensionOption(key: 'bigint', label: 'BIGINT'),
            ],
          ),
          DimensionAxis(
            key: 'logging',
            label: 'Logging',
            options: [
              DimensionOption(key: 'off', label: 'Off'),
              DimensionOption(key: 'on', label: 'On'),
            ],
          ),
        ],
        rows: [
          DimensionRow(
            i: 100030,
            values: {'sync': 'S0', 'format': 'integer', 'logging': 'off'},
          ),
          DimensionRow(
            i: 100040,
            values: {'sync': 'S0', 'format': 'bigint', 'logging': 'off'},
          ),
          DimensionRow(
            i: 100342,
            values: {'sync': 'S3', 'format': 'bigint', 'logging': 'on'},
          ),
        ],
      );
    });

    test('resolves with no draft and no preferences', () {
      final resolution = resolver.resolve(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {100030, 100040, 100342},
        draftId: null,
        preferences: null,
        pinValues: null,
      );

      // With 2 options on first axis, no forced selection
      expect(resolution.axes[0].availableOptions, ['S0', 'S3']);
      expect(resolution.axes[0].isWaiting, true);
      expect(resolution.isComplete, false);
    });

    test('resolves from draft ID initializes preferences', () {
      final resolution = resolver.resolve(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {100030, 100040, 100342},
        draftId: 100030,
        preferences: null,
        pinValues: null,
      );

      // Should initialize from draft: S0, integer, off
      expect(resolution.axes[0].selectedOption, 'S0');
      expect(resolution.axes[1].selectedOption, 'integer');
      expect(resolution.axes[2].selectedOption, 'off');
      expect(resolution.isComplete, true);
      expect(resolution.resolvedId, 100030);
    });

    test('forces single available option', () {
      final resolution = resolver.resolve(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {100030, 100040, 100342},
        draftId: null,
        preferences: {'sync': 'S3'}, // Only one row with S3
        pinValues: null,
      );

      expect(resolution.axes[0].selectedOption, 'S3');
      expect(resolution.axes[0].isForced, false); // User selected it

      // After selecting S3, only one format is available (bigint)
      expect(resolution.axes[1].availableOptions, ['bigint']);
      expect(resolution.axes[1].selectedOption, 'bigint');
      expect(resolution.axes[1].isForced, true); // Auto-selected

      // And only one logging option (on)
      expect(resolution.axes[2].selectedOption, 'on');
      expect(resolution.axes[2].isForced, true);

      expect(resolution.isUnique, true);
      expect(resolution.resolvedId, 100342);
    });

    test('applies pin values before resolving', () {
      final resolution = resolver.resolve(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {100030, 100040, 100342},
        draftId: null,
        preferences: null,
        pinValues: {'sync': 'S0'}, // Pin sync to S0
      );

      expect(resolution.axes[0].selectedOption, 'S0');
      expect(resolution.axes[0].isPinned, true);

      // With S0 pinned, two formats available
      expect(resolution.axes[1].availableOptions, ['integer', 'bigint']);
      expect(resolution.axes[1].isWaiting, true);
    });

    test('detects catalog mismatch', () {
      final resolution = resolver.resolve(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {
          100030,
          100040,
          100342,
          999999,
        }, // 999999 is active but not in dimension set
        draftId: 999999,
        preferences: null,
        pinValues: null,
      );

      expect(resolution.catalogMismatch, true);
    });

    test('recomputes from beginning after choice change', () {
      // Start with S0
      var resolution = resolver.resolve(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {100030, 100040, 100342},
        draftId: 100030,
        preferences: null,
        pinValues: null,
      );

      expect(resolution.resolvedId, 100030);

      // Change to S3
      resolution = resolver.resolveWithChoice(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {100030, 100040, 100342},
        draftId: 100030,
        preferences: resolution.axes.fold<Map<String, String>>({}, (map, axis) {
          if (axis.selectedOption != null) {
            map[axis.axisKey] = axis.selectedOption!;
          }
          return map;
        }),
        pinValues: null,
        axisKey: 'sync',
        optionKey: 'S3',
      );

      // Should resolve to 100342 (S3, bigint, on)
      expect(resolution.resolvedId, 100342);
    });

    test('handles no available options gracefully', () {
      final resolution = resolver.resolve(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {}, // No active IDs
        draftId: null,
        preferences: null,
        pinValues: null,
      );

      expect(resolution.candidateCount, 0);
      expect(resolution.isComplete, false);
    });

    test('preserves user preference when compatible', () {
      final resolution = resolver.resolve(
        dimensionSet: tableTypeDimensionSet,
        activeIds: {100030, 100040, 100342},
        draftId: null,
        preferences: {'sync': 'S0', 'format': 'bigint'},
        pinValues: null,
      );

      // User preferences should be respected
      expect(resolution.axes[0].selectedOption, 'S0');
      expect(resolution.axes[1].selectedOption, 'bigint');

      // Logging should be forced to 'off' (only option for S0+bigint)
      expect(resolution.axes[2].selectedOption, 'off');
      expect(resolution.axes[2].isForced, true);

      expect(resolution.resolvedId, 100040);
    });

    group('ID round trips', () {
      test('encodes dimension values to ID', () {
        // Resolution should find the correct ID for given dimension values
        final resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040, 100342},
          draftId: null,
          preferences: {'sync': 'S3', 'format': 'bigint', 'logging': 'on'},
          pinValues: null,
        );

        expect(resolution.resolvedId, 100342);
        expect(resolution.isComplete, true);
      });

      test('decodes ID back to dimension values', () {
        // Resolution from draft ID should extract the correct dimension values
        final resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040, 100342},
          draftId: 100342,
          preferences: null,
          pinValues: null,
        );

        expect(resolution.axes[0].selectedOption, 'S3');
        expect(resolution.axes[1].selectedOption, 'bigint');
        expect(resolution.axes[2].selectedOption, 'on');
        expect(resolution.resolvedId, 100342);
      });

      test('round trip preserves ID through preference cycle', () {
        // Encode: draft ID → dimension values
        var resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040, 100342},
          draftId: 100030,
          preferences: null,
          pinValues: null,
        );

        final originalId = resolution.resolvedId;
        expect(originalId, 100030);

        // Extract preferences
        final extractedPreferences = <String, String>{};
        for (final axis in resolution.axes) {
          if (axis.selectedOption != null) {
            extractedPreferences[axis.axisKey] = axis.selectedOption!;
          }
        }

        // Decode: dimension values → ID
        resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040, 100342},
          draftId: null,
          preferences: extractedPreferences,
          pinValues: null,
        );

        expect(resolution.resolvedId, originalId);
      });
    });

    group('Malformed bindings', () {
      test('handles missing axis in preferences', () {
        final resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040, 100342},
          draftId: null,
          preferences: {'sync': 'S0', 'nonexistent_axis': 'value'},
          pinValues: null,
        );

        // Should ignore nonexistent axis and continue with valid ones
        expect(resolution.axes[0].selectedOption, 'S0');
        expect(resolution.axes[1].isWaiting, true);
      });

      test('handles invalid option key in preferences', () {
        final resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040, 100342},
          draftId: null,
          preferences: {'sync': 'S0', 'format': 'invalid_format'},
          pinValues: null,
        );

        // Should use valid preference and ignore invalid one
        expect(resolution.axes[0].selectedOption, 'S0');
        // Invalid format preference should be ignored, leaving format waiting
        expect(resolution.axes[1].isWaiting, true);
      });

      test('handles invalid option key in pin values', () {
        final resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040, 100342},
          draftId: null,
          preferences: null,
          pinValues: {'sync': 'invalid_sync'},
        );

        // A broken pin must never become an editable axis.
        expect(resolution.axes[0].isPinned, true);
        expect(resolution.axes[0].selectedOption, isNull);
        expect(resolution.candidateCount, 0);
        expect(resolution.resolvedId, isNull);
      });

      test('handles empty dimension set', () {
        final emptySet = DimensionSet(typexGroup: 4, axes: [], rows: []);

        final resolution = resolver.resolve(
          dimensionSet: emptySet,
          activeIds: {},
          draftId: null,
          preferences: null,
          pinValues: null,
        );

        expect(resolution.axes, isEmpty);
        expect(resolution.isComplete, false);
      });

      test('handles dimension set with no rows', () {
        final noRowsSet = DimensionSet(
          typexGroup: 4,
          axes: tableTypeDimensionSet.axes,
          rows: [],
        );

        final resolution = resolver.resolve(
          dimensionSet: noRowsSet,
          activeIds: {},
          draftId: null,
          preferences: null,
          pinValues: null,
        );

        expect(resolution.candidateCount, 0);
        expect(resolution.isComplete, false);
      });

      test('handles draft ID not in active set', () {
        final resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040}, // 100342 not active
          draftId: 100342, // But draft references it
          preferences: null,
          pinValues: null,
        );

        // A saved inactive ID is unavailable, not a missing active coordinate.
        expect(resolution.catalogMismatch, false);
        expect(resolution.resolvedId, isNull);
      });

      test('handles conflicting preferences and pins', () {
        final resolution = resolver.resolve(
          dimensionSet: tableTypeDimensionSet,
          activeIds: {100030, 100040, 100342},
          draftId: null,
          preferences: {'sync': 'S0'}, // User prefers S0
          pinValues: {'sync': 'S3'}, // But pinned to S3
        );

        // Pin should override preference
        expect(resolution.axes[0].selectedOption, 'S3');
        expect(resolution.axes[0].isPinned, true);
      });
    });
  });
}
