# JCore

> Shared principles and contract references are consolidated in the [JCore Constitution](CONSTITUTION.md).

JCore is a multi-language foundation for data types, exact numeric values,
jsonc, UI bindings, catalogs, and synchronization. It serves as the **source of truth** for AIX MetaX taxonomy and type definitions.

**Current jcore version:** `v4.6.1`

## What's New in 4.6.1

**Breaking Changes:**
- **Dart:** Renamed `metax.dart` → `models.dart`
  - Update imports: `package:jcore/metax.dart` → `package:jcore/models.dart`
- **Go:** Renamed `go/metax` → `go/models`
  - Update imports: `github.com/codexpilot/jcore/go/metax` → `github.com/codexpilot/jcore/go/models`

**Improvements:**
- Completed entity → model terminology migration across all documentation
- Enhanced package documentation with physical vs logical separation explanations
- Created comprehensive documentation index (docs/INDEX.md)
- Consolidated duplicate documentation
- Improved consistency across Dart and Go implementations

## What's New in 4.4.0

**Data Module Migration** - The former `jdata` Dart module is now named `data`.
Use `package:jcore/data.dart` for direct data API imports. The legacy
`package:jcore/jdata.dart` entry point remains as a deprecated compatibility
re-export.

## What's New in 4.2.0

**JUX UI/UX Framework** - Complete metadata-driven UI framework with reactive ViewModels that work with dynamic schemas without code generation. See [JUX Framework](#jux-framework) below.

## Current implementation

The Dart `jcore` package lives at [`dart`](dart). Its public package name and
import remain `jcore` and `package:jcore/jcore.dart`.

**Implemented:**
- **data** - Data types, exact numeric values, JSONC, and QueryService interface
- **models** - MetaX models (Go and Dart implementations)
- **jux** - UI/UX framework with reactive ViewModels (Dart)
- **metax** - MetaX session, schema sync, and native client support (Dart)

**Planned:**
- jsync and other language implementations

The Go implementation lives at [`go`](go) and provides two packages: 
`models` (MetaX type definitions) and `data` (data operations and DbContext).

## Language folders

- `dart` — Dart implementation: data, models, and jux packages
- `go` — Go implementation: metax and data packages
- `pgsql`, `javascript`, `java`, `swift`, `csharp`, and `cplusplus` — coming
  soon.

Consumers that depend on JCore through Git should select the Dart package
subdirectory:

```yaml
dependencies:
  jcore:
    git:
      url: https://github.com/codexpilot/jcore.git
      ref: main
      path: dart
```

For the data type registry, package APIs, and Numeric behavior, see the
[Dart package README](docs/dart/README.md). For the Go implementation,
see the [Go README](go/README.md). For module boundaries and
future language organization, see the
[architecture overview](docs/architecture/README.md).
Browse the documentation index in [docs/README.md](docs/README.md).
Contributor credit is listed in [CONTRIBUTORS.md](CONTRIBUTORS.md).

## MetaX Taxonomy

JCore defines the canonical taxonomy for AIX MetaX systems:

**11 Core MetaX Types:**
1. **DomainX** - Domain hierarchy and scope configuration
2. **TypeG** - Type group catalog (organizes types into semantic categories)
3. **TypeX** - Type catalog (all system types with group-based ID construction)
4. **TableX** - Physical table metadata
5. **ColumnX** - Physical column metadata
6. **ModelX** - Logical model metadata
7. **FieldX** - Logical field metadata
8. **QueryX** - Query operation metadata
9. **ParamX** - Query parameter metadata
10. **SqlX** - SQL template metadata
11. **MapX** - Relationship and mapping registry

**Taxonomy Documentation:**
- **[ID Patterns](docs/taxonomy/ID-PATTERNS.md)** - Singular/plural ID naming (dxi/dxis, mxi/mxis, etc.)
- **[System Columns](docs/taxonomy/SYSTEM-COLUMNS.md)** - Standard column definitions (i, d, e, a, etc.)
- **[Parent Rules](docs/taxonomy/PARENT-RULES.md)** - Self-referential p/ps architectural rules
- **[Type Patterns](docs/taxonomy/TYPE-PATTERNS.md)** - Type suffix patterns (dtx, ttx, ctx, etc.)

These definitions are the **source of truth** for all AIX implementations.

## JUX Framework

**JUX** (JCore UI/UX) is a metadata-driven UI framework that enables building reactive interfaces for dynamic schemas without code generation.

### Architecture

```
JUX (Presentation) → Data → Backend
   ViewModels         QueryService    HTTP/DB
```

### Core Components

**1. QueryService (data)**
- Abstract interface for data operations
- Applications implement for their specific backends
- Query-based pattern: operations identified by integer IDs

**2. ViewModels (jux)**

Three reactive ViewModels that work with ANY model defined through MetaX:

- **ViewModel** (Base) - Reactive state management
  - Loading and error states
  - ChangeNotifier for automatic UI updates
  - Pure Dart (testable without Flutter)

- **JuxFormViewModel** - Edit views
  - Validation and dirty tracking
  - Metadata-driven type coercion
  - Save/discard operations

- **JuxCollectionViewModel** - List views
  - Pagination and search
  - Filtering and selection
  - Display value formatting

- **JuxInspectionViewModel** - Read-only detail views
  - Single record display
  - Lightweight (no editing logic)

### Key Features

- ✅ Works with ANY model created in ContextStudio
- ✅ No code generation required
- ✅ No recompilation when users create new models
- ✅ Type safety through metadata validation
- ✅ Fully testable (ViewModels are pure Dart)
- ✅ Reactive updates via ChangeNotifier

### Usage Example

```dart
import 'package:jcore/data.dart';
import 'package:jcore/jux.dart';

// 1. Implement QueryService for your backend
class MyQueryService implements QueryService {
  @override
  Future<dynamic> executeQuery(int queryId, Map<String, dynamic> params) {
    // Route to your backend services
    if (queryId == 1000) return modelService.list(params);
    if (queryId == 1001) return modelService.get(params['i']);
    // ...
  }
}

// 2. Create ViewModel
final formVM = JuxFormViewModel(
  queryService: MyQueryService(),
  jux: viewDefinition,        // JUX view metadata
  model: modelMetadata,        // MetaX ModelX
  columns: columnMetadata,     // MetaX ColumnX
);

// 3. Load and edit
await formVM.load(recordId: 123);
formVM.updateField('name', 'New Value');

// 4. Validate and save
if (formVM.validate()) {
  final saved = await formVM.save();
}
```

### Integration with MetaX

JUX ViewModels use MetaX metadata for:
- **ModelX**: Model identity and relationships
- **ColumnX**: Data types, validation rules, labels
- **QueryX bindings**: List, get, save, delete operations

This enables a single ViewModel to work with customer, sales_order, or any other model without modification.

## MetaX Module

**MetaX** provides session management, schema synchronization, and state coordination for native Flutter applications built on the AIX metadata platform.

### Architecture

```
MetaX (Native Client Support)
   ↓
MetaXAppController → RecordWorkspaceController → SurfaceController
   (Bootstrap)         (Destinations/Surfaces)      (Panel/Draft)
       ↓                      ↓                           ↓
   Gateway             DbContext Cache              ViewModels
       ↓                      ↓                           ↓
   AIXHub             Query Results               User Interface
```

### Core Controllers

**1. MetaXAppController** (`package:jcore/metax.dart`)
- Bootstrap lifecycle: sign-in → schema sync → channel selection → active
- Schema validation and retry on failure
- Late response protection (generation-based)
- Multi-window session coordination

**2. RecordWorkspaceController** (`package:jcore/jux.dart`)
- Destination navigation with history
- Retained surfaces across navigation
- Draft preservation across all surfaces
- Guarded sign-out (protects pending edits)

**3. SurfaceController** (`package:jcore/jux.dart`)
- Selection and panel transitions
- Visit token isolation (prevents stale callbacks)
- Draft revision counter (concurrent edit detection)
- Save semantics: preserve typing during async save

### Key Features

- ✅ Full application lifecycle (sign-in → active → sign-out)
- ✅ Automatic schema sync from AIXHub
- ✅ Multi-window support with isolated data scopes
- ✅ Concurrent edit detection and resolution
- ✅ Late response protection via generation counters
- ✅ Guard mechanisms for pending drafts

### Usage Example

```dart
import 'package:jcore/data.dart';
import 'package:jcore/jux.dart';
import 'package:jcore/metax.dart';

// 1. Create gateway with HTTP transport
final gateway = MetaXGateway(baseUrl: 'https://api.example.com');

// 2. Create app controller
final app = MetaXAppController(
  appId: 'my-app',
  client: gateway,
  validateSchema: (schema) {
    // Optional: validate workspace schema
    if (schema.version < requiredVersion) {
      throw Exception('Schema version too old');
    }
  },
);

// 3. Sign in
await app.signIn(username, password);

// 4. On sync success, select channel
if (app.stage == MetaXStage.selectingChannel) {
  app.selectChannel(channelId);
}

// 5. Create workspace controller for active window
final workspace = RecordWorkspaceController(
  router: app.router,
  dbContext: app.data!.dbContext,
  path: 'app.workspace',
  workspace: workspaceDef,
  surfaces: surfaceDefs,
  panels: panelDefs,
  sources: dataSources,
);

// 6. Navigate to destination
workspace.activate('modelx');

// 7. Access active surface
final surface = workspace.active;
await surface?.startEdit();
surface?.updateField('name', 'New Value', surface.currentVisit!);
await surface?.save(surface.draftRevision);
```

### Integration with AIX Platform

The MetaX module connects native Flutter applications to the AIX platform:

- **MetaXGateway**: HTTP transport to AIXHub for authentication and schema sync
- **MetaXQueryService**: Routes DbContext queries to AIXHub QueryX endpoints
- **MetaXWorkspaceSchema**: Synced workspace, surface, and panel definitions
- **FieldRules**: Metadata-driven validation from FieldX definitions

## Verification

```bash
./verify_jcore.sh
```

The script runs the Dart analyzer and the test suite in
[`dart/test/jcore_test.dart`](dart/test/jcore_test.dart). Each successful check
prints one line. Failed checks print their command output.
