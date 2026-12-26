/// jux - JCore UI/UX framework for metadata-driven interfaces.
///
/// Provides the UIG/UIX catalog, versioned UX definitions, and reactive
/// ViewModels organized around workspace → surface → panel → control hierarchy.
///
/// ## Catalog and Taxonomy
///
/// - **UIG**: UI Groups (workspace, navigation, surface, panel, control)
/// - **UIX**: UI Types with stable IDs and codes within group ranges
/// - **IUxDef**: Versioned JSON definitions referencing UIX types
/// - **IBar**: Layout spans, growth weights and behaviour for JUX items
///
/// ## ViewModels
///
/// - **IViewModel**: Base interface with reactive state (loading, error)
/// - **WorkspaceViewModel**: Workspace-level navigation and state
/// - **FormViewModel**: Edit views with validation and dirty tracking
/// - **CollectionViewModel**: List views with pagination and search
/// - **InspectionViewModel**: Read-only detail views
///
/// ## Usage
///
/// ```dart
/// import 'package:jcore/data.dart';
/// import 'package:jcore/jux.dart';
///
/// // Parse a workspace definition
/// final workspaceDef = WorkspaceDef.fromJson(jsonDecode(workspaceJson));
/// final errors = workspaceDef.validate();
///
/// // Create workspace view model
/// final workspaceVM = WorkspaceViewModel(
///   queryService: myQueryService,
///   workspace: workspaceDef,
/// );
///
/// // Navigate
/// await workspaceVM.navigateTo('data');
/// ```
///
/// ## Architecture
///
/// ```
/// Workspace → Surface → Panel → Control
///     ↓         ↓         ↓        ↓
/// WorkspaceCtrl SurfaceCtrl PanelVM  FieldControl
///     ↓         ↓         ↓
/// QueryService (from package:jcore/data.dart)
/// ```
library;

// UIG/UIX catalog and validation
export 'src/jux/catalog.dart';

// UI definition parsing and validation
export 'src/jux/bar.dart';
export 'src/jux/surface_layout.dart';
export 'src/jux/dock_bar.dart';
export 'src/jux/workspace_bar.dart';
export 'src/jux/uxdef.dart';
export 'src/jux/panel_workspace.dart';
export 'src/jux/ux_identity.dart';
export 'src/jux/ux_messages.dart';
export 'src/jux/dimension_set.dart';
export 'src/jux/collection_view.dart';
export 'src/jux/collection_query.dart';
export 'src/jux/dimension_resolver.dart';
export 'src/jux/collection_layout_resolver.dart';

// Base ViewModel with reactive state management
export 'src/jux/view_model.dart';

// Workspace and composed view models
export 'src/jux/workspace_view_model.dart';

// Panel-level ViewModels for different view types
export 'src/jux/form_view_model.dart';
export 'src/jux/collection_view_model.dart';
export 'src/jux/inspection_view_model.dart';

// StateRouter for framework-neutral state management
export 'src/jux/state_router.dart';

// Visit tokens for edit session isolation
export 'src/jux/visit_token.dart';

// Surface controller for state management
export 'src/jux/surface_controller.dart';
export 'src/jux/workspace_controller.dart';
export 'src/jux/action_context.dart';
