import 'dart:convert';

import 'package:jcore/data.dart' show Numeric;
import 'package:jcore/jux.dart';
import 'package:jcore/metax.dart' show WorkspaceSchema;
import 'package:test/test.dart';

void main() {
  group('IBar', () {
    test('one unit is 160 dp with independent layout defaults', () {
      final IBar bar = Bar();
      expect(bar.minCol, 1);
      expect(bar.span, Numeric('160'));
      expect(bar.minimumExtentDp, Numeric('160'));
      expect(bar.weight, Numeric('0'));
      expect(bar.behaviour, BarBehaviour.keep);
      expect(bar.alignment, (
        horizontal: BarAlign.stretch,
        vertical: BarAlign.stretch,
      ));
      expect(bar.anchor, isEmpty);
      expect(bar.collapseOrder, isNull);
    });

    test(
      'minimum counts whole units of a decimal span independently of growth',
      () {
        final IBar bar = Bar(
          minCol: 2,
          span: Numeric('160.25'),
          weight: Numeric('0.25'),
          behaviour: BarBehaviour.wrap,
        );
        expect(bar.minimumExtentDp, Numeric('320.5'));
        expect(bar.weight, Numeric('0.25'));
        expect(bar.behaviour, BarBehaviour.wrap);
        expect(Bar(minCol: 20).minimumExtentDp, Numeric('3200'));
      },
    );

    test('anchors are copied, immutable and independent of alignment', () {
      final edges = {BarAnchor.bottom, BarAnchor.start};
      final bar = Bar(
        anchor: edges,
        alignment: (horizontal: BarAlign.end, vertical: BarAlign.center),
      );
      edges.clear();
      expect(bar.anchor, {BarAnchor.bottom, BarAnchor.start});
      expect(bar.anchor.clear, throwsUnsupportedError);
      expect(bar.alignment.horizontal, BarAlign.end);
      expect(bar.alignment.vertical, BarAlign.center);
    });

    test(
      'round trips decimal scale, both axes, multiple edges and collapse order',
      () {
        final bar = Bar.fromJson({
          'minCol': 2,
          'span': '160.500000000000000001',
          'weight': '0.1250',
          'behaviour': 'collapse',
          'collapseOrder': 1,
          'alignment': {'horizontal': 'start', 'vertical': 'end'},
          'anchor': ['top', 'end', 'bottom'],
        });
        final copy = Bar.fromJson(jsonDecode(jsonEncode(bar)));
        expect(copy.span.toString(), '160.500000000000000001');
        expect(copy.weight.toString(), '0.1250');
        expect(copy.minCol, 2);
        expect(copy.behaviour, BarBehaviour.collapse);
        expect(copy.collapseOrder, 1);
        expect(copy.alignment, (
          horizontal: BarAlign.start,
          vertical: BarAlign.end,
        ));
        expect(copy.anchor, {BarAnchor.top, BarAnchor.end, BarAnchor.bottom});
      },
    );

    test('rejects inconsistent requests from Dart callers', () {
      expect(() => Bar(minCol: 0), throwsArgumentError);
      expect(() => Bar(span: Numeric('-0.01')), throwsArgumentError);
      expect(() => Bar(weight: Numeric('-0.01')), throwsArgumentError);
      expect(() => Bar(collapseOrder: 1), throwsArgumentError);
      expect(
        () => Bar(behaviour: BarBehaviour.collapse, collapseOrder: -1),
        throwsArgumentError,
      );
    });

    test('rejects malformed layout metadata at the JSON boundary', () {
      for (final invalid in <Map<String, Object>>[
        {'minCol': 1.5},
        {'minCol': -1},
        {'span': 0},
        {'span': false},
        {'weight': -0.01},
        {'weight': double.infinity},
        {'weight': 'NaN'},
        {'behaviour': 'unknown'},
        {'behaviour': 'wrap', 'collapseOrder': 2},
        {'behaviour': 'collapse', 'collapseOrder': 'first'},
        {'alignment': 'center'},
        {
          'alignment': {'vertical': 'left'},
        },
        {'anchor': 'top'},
        {
          'anchor': ['center'],
        },
      ]) {
        expect(
          () => Bar.fromJson(invalid),
          throwsFormatException,
          reason: '$invalid',
        );
      }
    });
  });

  group('DockBar', () {
    test('the navigation dock is a single fixed 50 dp bar', () {
      final IBar dock = DockBar();
      expect(dock.span, Numeric('50'));
      expect(dock.minCol, 1);
      expect(dock.minimumExtentDp, Numeric('50'));
      expect(dock.weight, Numeric('0'));
      expect(dock.behaviour, BarBehaviour.keep);
      expect(DockBar.fromJson({}).span, dock.span);
    });

    test('custom thickness, alignment and anchors round trip', () {
      final dock = DockBar(
        span: Numeric('50.250'),
        alignment: (horizontal: BarAlign.center, vertical: BarAlign.start),
        anchor: {BarAnchor.end},
      );
      final copy = DockBar.fromJson(jsonDecode(jsonEncode(dock)));
      expect(copy.span.toString(), '50.250');
      expect(copy.alignment, dock.alignment);
      expect(copy.anchor, dock.anchor);
    });

    test('rejects invalid thickness and rules that alter the fixed dock', () {
      expect(() => DockBar(span: Numeric('0')), throwsArgumentError);
      for (final invalid in <Map<String, Object>>[
        {'span': -1},
        {'minCol': 2},
        {'weight': 0.5},
        {'behaviour': 'wrap'},
        {'behaviour': 'collapse'},
      ]) {
        expect(() => DockBar.fromJson(invalid), throwsFormatException);
      }
    });
  });

  group('WorkspaceBar', () {
    test('Workspace defaults block a side dock through 375 dp', () {
      const workspace = WorkspaceDef(
        key: 'studio',
        schemaVersion: 1,
        uix: UIX.deskWorkspace,
        title: 'Studio',
        destinations: [
          DestinationDef(id: 'models', label: 'Models', viewKey: 'records'),
        ],
        initialDestination: 'models',
      );
      final WorkspaceBar bar = workspace.bar;
      expect(bar.span, Numeric('160'));
      expect(bar.dock.span, Numeric('50'));
      expect(bar.minWidthForSideDock, 375);
      expect(bar.allowsSideDock(320), isFalse);
      expect(bar.allowsSideDock(375), isFalse);
      expect(bar.allowsSideDock(375.01), isTrue);
      expect(bar.allowsSideDock(376), isTrue);
      expect(bar.capacityFor(320, sideDock: true), 2);
      expect(bar.capacityFor(375, sideDock: true, horizontalInsets: 10), 2);
      expect(bar.capacityFor(376, sideDock: true, horizontalInsets: 10), 1);
    });

    test(
      'only Compact caps capacity and window width determines its class',
      () {
        final bar = WorkspaceBar();
        for (final (width, side, bottom) in [
          (319.0, 1, 1),
          (599.99, 2, 2),
          (600.0, 3, 3),
          (640.0, 3, 4),
          (690.0, 4, 4),
          (840.0, 4, 5),
          (1200.0, 7, 7),
          (1920.0, 11, 12),
        ]) {
          expect(
            bar.capacityFor(width, sideDock: true),
            side,
            reason: 'side $width',
          );
          expect(bar.capacityFor(width), bottom, reason: 'bottom $width');
        }
        expect(bar.capacityFor(690, sideDock: true, horizontalInsets: 1), 3);
        expect(bar.capacityFor(320, horizontalInsets: 330), 0);
      },
    );

    test('custom workspace limits round trip with shared Bar properties', () {
      final original = WorkspaceBar(
        span: Numeric('160.0'),
        weight: Numeric('0.75'),
        behaviour: BarBehaviour.wrap,
        minWidthForSideDock: 410.5,
        dock: DockBar(span: Numeric('60')),
      );
      final copy = WorkspaceBar.fromJson(jsonDecode(jsonEncode(original)));
      expect(copy.span, original.span);
      expect(copy.weight, original.weight);
      expect(copy.behaviour, original.behaviour);
      expect(copy.dock.span, original.dock.span);
      expect(copy.allowsSideDock(410.5), isFalse);
      expect(copy.allowsSideDock(411), isTrue);
      expect(copy.capacityFor(690, sideDock: true), 3);
      expect(copy.capacityFor(700, sideDock: true), 4);
      expect(copy.capacityFor(640), 4);
      expect(Bar().toJson(), isNot(contains('dock')));
    });

    test('fractional content and dock spans use the exact fit boundary', () {
      final bar = WorkspaceBar(
        span: Numeric('170.1'),
        dock: DockBar(span: Numeric('50.3')),
      );
      expect(bar.capacityFor(680.4), 4);
      expect(bar.capacityFor(730.7, sideDock: true), 4);
      expect(bar.capacityFor(730.69, sideDock: true), 3);
      expect(bar.capacityFor(730.8, sideDock: true, horizontalInsets: 0.1), 4);
    });

    test('rejects malformed workspace dimensions', () {
      expect(() => WorkspaceBar(minWidthForSideDock: -1), throwsArgumentError);
      expect(() => WorkspaceBar.fromJson({'dock': 50}), throwsFormatException);
      expect(
        () => WorkspaceBar.fromJson({
          'dock': {'span': double.nan},
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'field',
            contains('dock.span'),
          ),
        ),
      );
      expect(
        () => WorkspaceBar.fromJson({'minWidthForSideDock': 'wide'}),
        throwsFormatException,
      );
      expect(
        () => WorkspaceBar().capacityFor(double.infinity),
        throwsArgumentError,
      );
      expect(
        () => WorkspaceBar().capacityFor(600, horizontalInsets: -1),
        throwsArgumentError,
      );
    });
  });

  const panel = {
    'key': 'list',
    'schemaVersion': 1,
    'uix': 10000,
    'title': 'Models',
    'dataSchemaRef': 'modelx',
    'fields': <Object>[],
    'commands': <Object>[],
  };

  group('JUX bar bindings', () {
    test('every Panel gets the shared action bar unless configured', () {
      final config = PanelDef.fromJson(panel).actionBar;
      expect(config.placement, ActionBarPlacement.defaultPlacement);
      expect(config.showLabels, isFalse);
      final inline = PanelDef.fromJson({
        ...panel,
        'actionBar': {'placement': 'inline'},
      });
      expect(inline.actionBar.placement, ActionBarPlacement.inline);
    });

    test('Panels start at 2 units even when their bar is omitted', () {
      expect(PanelDef.fromJson(panel).bar.minCol, 2);
      final parsed = PanelDef.fromJson({
        ...panel,
        'bar': {'weight': 1},
      });
      expect(parsed.bar.minCol, 2);
      expect(parsed.bar.span, Numeric('160'));
      expect(parsed.bar.minimumExtentDp, Numeric('320'));
      expect(parsed.validate(), isEmpty);
    });

    test(
      'Panels reject a minimum below 2 from metadata and typed definitions',
      () {
        expect(
          () => PanelDef.fromJson({
            ...panel,
            'bar': {'minCol': 1},
          }),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'field',
              contains('list.bar.minCol'),
            ),
          ),
        );
        final invalid = PanelDef(
          key: 'list',
          schemaVersion: 1,
          uix: UIX.collectionPanel,
          title: 'Models',
          dataSchemaRef: 'modelx',
          fields: const [],
          commands: const [],
          bar: Bar(),
        );
        expect(invalid.validate().single, contains('list.bar.minCol'));
      },
    );

    test('field errors identify the owning Panel and field', () {
      expect(
        () => FieldBinding.fromJson({
          'key': 'n',
          'label': 'Name',
          'control': 'text',
          'bar': {'weight': -1},
        }, 'form'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'field',
            contains('form.fields[n].bar.weight'),
          ),
        ),
      );
      expect(
        () => PanelDef.fromJson({...panel, 'bar': 2}),
        throwsFormatException,
      );
    });

    test(
      'single-destination selection preserves each level of layout metadata',
      () {
        final schema = WorkspaceSchema.fromJson({
          'workspace': {
            'key': 'studio',
            'schemaVersion': 1,
            'uix': 1,
            'title': 'Studio',
            'initialDestination': 'models',
            'destinations': [
              {'id': 'models', 'label': 'Models', 'viewKey': 'records'},
            ],
            'bar': {
              'span': 165,
              'minWidthForSideDock': 400,
              'dock': {'span': 54},
            },
          },
          'surfaces': [
            {
              'key': 'records',
              'schemaVersion': 1,
              'uix': 1000,
              'title': 'Records',
              'supportedWorkspaces': [1],
              'viewModelBinding': 'composed',
              'panels': {
                'desktop': {'left': 'list'},
                'mobile': {'startingPanel': 'list'},
              },
              'bar': {'minCol': 2, 'weight': 1.5},
            },
          ],
          'panels': [
            {
              ...panel,
              'bar': {
                'span': 165,
                'anchor': ['start'],
              },
              'fields': [
                {
                  'key': 'n',
                  'label': 'Name',
                  'control': 'text',
                  'bar': {'behaviour': 'wrap', 'weight': 0.5},
                },
              ],
            },
          ],
        }, destinationId: 'models');
        expect(schema.workspace.bar.span, Numeric('165'));
        expect(schema.workspace.bar.minWidthForSideDock, 400);
        expect(schema.workspace.bar.dock.span, Numeric('54'));
        expect(schema.surface.bar!.weight, Numeric('1.5'));
        final collection = schema.panels['list']!;
        expect(collection.bar.minimumExtentDp, Numeric('330'));
        expect(collection.bar.anchor, {BarAnchor.start});
        final field = collection.fields.single.bar!;
        expect(field.minCol, 1);
        expect(field.behaviour, BarBehaviour.wrap);
        expect(field.weight, Numeric('0.5'));
      },
    );
  });
}
