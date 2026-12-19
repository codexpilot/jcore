import 'package:test/test.dart';
import 'package:jcore/jux.dart';
import 'package:jcore/data.dart';

void main() {
  group('Collection view preference initialization', () {
    late StateRouter router;
    late DbContext db;

    setUp(() {
      router = StateRouter();
      db = DbContext();
    });

    WorkspaceController createWorkspace({
      required String initialDestination,
      required Map<String, PanelDef> panels,
    }) {
      final workspace = WorkspaceDef(
        key: 'test_workspace',
        schemaVersion: 1,
        uix: UIX.deskWorkspace,
        title: 'Test Workspace',
        initialDestination: initialDestination,
        destinations: [
          DestinationDef(id: 'modelx', label: 'ModelX', viewKey: 'editor'),
          DestinationDef(
            id: 'modelx_alt',
            label: 'ModelX (Alt)',
            viewKey: 'editor',
          ),
        ],
      );

      final surfaces = {
        'editor': SurfaceDef(
          key: 'editor',
          schemaVersion: 1,
          uix: UIX.recordSurface,
          title: 'Record Editor',
          supportedWorkspaces: [UIX.deskWorkspace.i],
          viewModelBinding: 'modelx',
          panels: PanelComposition(
            mobile: MobilePanels(
              startingPanel: 'collection',
              transitions: {
                'collection': 'inspection',
                'inspection': 'form',
              },
            ),
            desktop: DesktopPanels(
              left: 'collection',
              center: 'inspection',
              right: 'form',
            ),
          ),
        ),
      };

      final sources = {
        'modelx': (modelId: 104, writeQueryId: 208),
      };

      return WorkspaceController(
        router: router,
        dbContext: db,
        path: 'workspace',
        workspace: workspace,
        surfaces: surfaces,
        panels: panels,
        sources: sources,
      );
    }

    PanelDef createPanel({
      required String key,
      required UIX uix,
      CollectionView? collectionView,
    }) {
      return PanelDef(
        key: key,
        schemaVersion: collectionView != null ? 3 : 1,
        uix: uix,
        title: 'Test Panel',
        dataSchemaRef: 'modelx',
        fields: const [],
        commands: const [],
        collectionView: collectionView,
      );
    }

    test('Requirement 1: Initialize preference from Panel defaultMode on Surface creation', () {
      final collectionView = CollectionView(
        modes: const [1, 2, 3],
        defaultMode: 'auto',
        titleField: 'n',
        supportingFields: const ['c', 'i'],
      );

      final panels = {
        'collection': createPanel(
          key: 'collection',
          uix: UIX.collectionPanel,
          collectionView: collectionView,
        ),
        'inspection': createPanel(key: 'inspection', uix: UIX.inspectionPanel),
        'form': createPanel(key: 'form', uix: UIX.formPanel),
      };

      final workspace = createWorkspace(
        initialDestination: 'modelx',
        panels: panels,
      );
      addTearDown(workspace.dispose);

      // Activate workspace - this should initialize the preference
      workspace.activate('modelx');

      // Get the surface controller
      final surface = workspace.active;
      expect(surface, isNotNull, reason: 'Surface should be created');

      // Check initial preference equals default mode
      final preference = surface!.getCollectionViewPreference('collection');
      expect(preference, equals('auto'),
          reason: 'Initial preference should equal defaultMode');
    });

    test('Requirement 2: Use configured defaultMode value', () {
      // Test with 1 (List) as default
      final collectionView = CollectionView(
        modes: const [1, 2],
        defaultMode: 1, // List mode
        titleField: 'n',
        supportingFields: const ['c'],
      );

      final panels = {
        'collection': createPanel(
          key: 'collection',
          uix: UIX.collectionPanel,
          collectionView: collectionView,
        ),
        'inspection': createPanel(key: 'inspection', uix: UIX.inspectionPanel),
        'form': createPanel(key: 'form', uix: UIX.formPanel),
      };

      final workspace = createWorkspace(
        initialDestination: 'modelx',
        panels: panels,
      );
      addTearDown(workspace.dispose);

      workspace.activate('modelx');
      final surface = workspace.active!;

      expect(surface.getCollectionViewPreference('collection'), equals(1));
    });

    test('Requirement 3: Independent preferences for different destinations', () {
      final collectionView = CollectionView(
        modes: const [1, 2, 3],
        defaultMode: 'auto',
        titleField: 'n',
        supportingFields: const ['c', 'i'],
      );

      final panels = {
        'collection': createPanel(
          key: 'collection',
          uix: UIX.collectionPanel,
          collectionView: collectionView,
        ),
        'inspection': createPanel(key: 'inspection', uix: UIX.inspectionPanel),
        'form': createPanel(key: 'form', uix: UIX.formPanel),
      };

      final workspace = createWorkspace(
        initialDestination: 'modelx',
        panels: panels,
      );
      addTearDown(workspace.dispose);

      // Activate first destination
      workspace.activate('modelx');
      final surface1 = workspace.active!;

      // Change preference in first destination
      surface1.setCollectionViewPreference('collection', 2); // Grid
      expect(surface1.getCollectionViewPreference('collection'), equals(2));

      // Switch to second destination
      workspace.activate('modelx_alt');
      final surface2 = workspace.active!;

      // Second destination should have independent preference (default)
      expect(surface2.getCollectionViewPreference('collection'), equals('auto'),
          reason: 'Different destination should have independent preference');

      // Change preference in second destination
      surface2.setCollectionViewPreference('collection', 1); // List
      expect(surface2.getCollectionViewPreference('collection'), equals(1));

      // Switch back to first destination - should preserve its preference
      workspace.activate('modelx');
      final surface1Again = workspace.active!;
      expect(surface1Again.getCollectionViewPreference('collection'),
          equals(2), // Grid
          reason: 'First destination should preserve its preference');
    });

    test('Requirement 4: Repeated selection emits zero notifications', () {
      final collectionView = CollectionView(
        modes: const [1, 2, 3],
        defaultMode: 1, // List mode
        titleField: 'n',
        supportingFields: const ['c', 'i'],
      );

      final panels = {
        'collection': createPanel(
          key: 'collection',
          uix: UIX.collectionPanel,
          collectionView: collectionView,
        ),
        'inspection': createPanel(key: 'inspection', uix: UIX.inspectionPanel),
        'form': createPanel(key: 'form', uix: UIX.formPanel),
      };

      final workspace = createWorkspace(
        initialDestination: 'modelx',
        panels: panels,
      );
      addTearDown(workspace.dispose);

      workspace.activate('modelx');
      final surface = workspace.active!;

      // Enroll observer to count notifications
      var notificationCount = 0;
      final (_, token) = router.enroll<SurfaceController>(
        surface.handle,
        (controller) {
          notificationCount++;
        },
        interests: {'collectionView'},
      );
      addTearDown(() => router.unroll(surface.handle, token));

      // Set preference to same value - should not notify
      surface.setCollectionViewPreference('collection', 1); // List
      expect(notificationCount, equals(0),
          reason: 'Setting same preference should not notify');

      // Set to different value - should notify
      surface.setCollectionViewPreference('collection', 2); // Grid
      expect(notificationCount, equals(1),
          reason: 'Setting different preference should notify once');

      // Set to same value again - should not notify
      surface.setCollectionViewPreference('collection', 2); // Grid
      expect(notificationCount, equals(1),
          reason: 'Setting same preference again should not notify');
    });

    test('Requirement 5: Observer with collectionView interest receives notification', () {
      final collectionView = CollectionView(
        modes: const [1, 2, 3],
        defaultMode: 'auto',
        titleField: 'n',
        supportingFields: const ['c', 'i'],
      );

      final panels = {
        'collection': createPanel(
          key: 'collection',
          uix: UIX.collectionPanel,
          collectionView: collectionView,
        ),
        'inspection': createPanel(key: 'inspection', uix: UIX.inspectionPanel),
        'form': createPanel(key: 'form', uix: UIX.formPanel),
      };

      final workspace = createWorkspace(
        initialDestination: 'modelx',
        panels: panels,
      );
      addTearDown(workspace.dispose);

      workspace.activate('modelx');
      final surface = workspace.active!;

      // Enroll observer with collectionView interest
      var receivedNotification = false;
      Object? notifiedPreference;
      final (_, token) = router.enroll<SurfaceController>(
        surface.handle,
        (controller) {
          receivedNotification = true;
          notifiedPreference = controller.getCollectionViewPreference('collection');
        },
        interests: {'collectionView'},
      );
      addTearDown(() => router.unroll(surface.handle, token));

      // Change preference - observer should be notified
      surface.setCollectionViewPreference('collection', 2); // Grid

      expect(receivedNotification, isTrue,
          reason: 'Observer with collectionView interest should receive notification');
      expect(notifiedPreference, equals(2), // Grid
          reason: 'Observer should see updated preference');
    });

    test('Requirement 6: Observer without collectionView interest does not receive notification', () {
      final collectionView = CollectionView(
        modes: const [1, 2, 3],
        defaultMode: 'auto',
        titleField: 'n',
        supportingFields: const ['c', 'i'],
      );

      final panels = {
        'collection': createPanel(
          key: 'collection',
          uix: UIX.collectionPanel,
          collectionView: collectionView,
        ),
        'inspection': createPanel(key: 'inspection', uix: UIX.inspectionPanel),
        'form': createPanel(key: 'form', uix: UIX.formPanel),
      };

      final workspace = createWorkspace(
        initialDestination: 'modelx',
        panels: panels,
      );
      addTearDown(workspace.dispose);

      workspace.activate('modelx');
      final surface = workspace.active!;

      // Enroll observer with different interests (not collectionView)
      var receivedNotification = false;
      final (_, token) = router.enroll<SurfaceController>(
        surface.handle,
        (controller) {
          receivedNotification = true;
        },
        interests: {'selectedRecordId', 'snapshot'},
      );
      addTearDown(() => router.unroll(surface.handle, token));

      // Change preference - observer should NOT be notified
      surface.setCollectionViewPreference('collection', 2); // Grid

      expect(receivedNotification, isFalse,
          reason: 'Observer without collectionView interest should not receive notification');
    });

    test('Requirement 7: Multiple observers receive independent notifications', () {
      final collectionView = CollectionView(
        modes: const [1, 2, 3],
        defaultMode: 'auto',
        titleField: 'n',
        supportingFields: const ['c', 'i'],
      );

      final panels = {
        'collection': createPanel(
          key: 'collection',
          uix: UIX.collectionPanel,
          collectionView: collectionView,
        ),
        'inspection': createPanel(key: 'inspection', uix: UIX.inspectionPanel),
        'form': createPanel(key: 'form', uix: UIX.formPanel),
      };

      final workspace = createWorkspace(
        initialDestination: 'modelx',
        panels: panels,
      );
      addTearDown(workspace.dispose);

      workspace.activate('modelx');
      final surface = workspace.active!;

      // Enroll multiple observers
      var observer1Count = 0;
      var observer2Count = 0;
      var observer3Count = 0;

      final (_, token1) = router.enroll<SurfaceController>(
        surface.handle,
        (controller) => observer1Count++,
        interests: {'collectionView'},
      );
      addTearDown(() => router.unroll(surface.handle, token1));

      final (_, token2) = router.enroll<SurfaceController>(
        surface.handle,
        (controller) => observer2Count++,
        interests: {'collectionView', 'snapshot'},
      );
      addTearDown(() => router.unroll(surface.handle, token2));

      final (_, token3) = router.enroll<SurfaceController>(
        surface.handle,
        (controller) => observer3Count++,
        interests: {'snapshot'}, // Does not include collectionView
      );
      addTearDown(() => router.unroll(surface.handle, token3));

      // Change preference
      surface.setCollectionViewPreference('collection', 2); // Grid

      expect(observer1Count, equals(1),
          reason: 'Observer 1 with collectionView interest should be notified');
      expect(observer2Count, equals(1),
          reason: 'Observer 2 with collectionView interest should be notified');
      expect(observer3Count, equals(0),
          reason: 'Observer 3 without collectionView interest should not be notified');
    });
  });
}
