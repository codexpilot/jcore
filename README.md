# JCore

> Shared principles and contract references are consolidated in the [JCore Constitution](CONSTITUTION.md).

JCore is a multi-language foundation for data types, exact numeric values,
jsonc, UI bindings, catalogs, and synchronization. It serves as the **source of truth** for AIX MetaX taxonomy and type definitions.

**Current JCore version** `4.9.2`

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
import remain `jcore` and `package:jcore/jcore.dart`. Native builds bundle
the [Rust implementation](rust/README.md) automatically. Install Rustup for
native development and keep `dart/` and `rust/` together in the checkout.
Portable web consumers use Dart. AIX clients that work with JDX or JDB are native-only and require the [Rust-only application policy](rust/README.md#rust-only-applications).

**Implemented:**
- **data** - Data types, exact numeric values, JSONC, and IQueryService interface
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
- [`rust`](rust/README.md) — native JSON processing, QueryX projection and collection operations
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
   ViewModels         IQueryService    HTTP/DB
```

### Core Components

**1. IQueryService (data)**
- Abstract interface for data operations
- Applications implement for their specific backends
- Query-based pattern: operations identified by integer IDs

**2. ViewModels (jux)**

Three reactive ViewModels that work with ANY model defined through MetaX:

- **IViewModel** (Base) - Reactive state management
  - Loading and error states
  - IChangeNotifier for automatic UI updates
  - Pure Dart (testable without Flutter)

- **FormViewModel** - Edit views
  - Validation and dirty tracking
  - Metadata-driven type coercion
  - Save/discard operations

- **CollectionViewModel** - List views
  - Pagination and search
  - Filtering and selection
  - Display value formatting

- **InspectionViewModel** - Read-only detail views
  - Single record display
  - Lightweight (no editing logic)

### Key Features

- ✅ Works with ANY model created in ContextStudio
- ✅ No code generation required
- ✅ No recompilation when users create new models
- ✅ Type safety through metadata validation
- ✅ Fully testable (ViewModels are pure Dart)
- ✅ Reactive updates via IChangeNotifier

### Usage Example

```dart
import 'package:jcore/data.dart';
import 'package:jcore/jux.dart';

// 1. Implement IQueryService for your backend
class MyQueryService implements IQueryService {
  @override
  Future<dynamic> executeQuery(int queryId, Map<String, dynamic> params) {
    // Route to your backend services
    if (queryId == 1000) return modelService.list(params);
    if (queryId == 1001) return modelService.get(params['i']);
    // ...
  }
}

// 2. Create ViewModel
final formVM = FormViewModel(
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
JuxAppController → WorkspaceController → SurfaceController
   (Bootstrap)         (Destinations/Surfaces)      (Panel/Draft)
       ↓                      ↓                           ↓
   Gateway             DbContext Cache              ViewModels
       ↓                      ↓                           ↓
   AIXHub             Query Results               User Interface
```

### Core Controllers

**1. JuxAppController** (`package:jcore/metax.dart`)
- Bootstrap lifecycle: sign-in → schema sync → channel selection → active
- Schema validation and retry on failure
- Late response protection (generation-based)
- Multi-window session coordination

**2. WorkspaceController** (`package:jcore/jux.dart`)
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

### Catalogs and workspace data

The [lookup contracts](dart/lib/src/metax/workspace_data.dart) separate
domain and TypeX reads. Before channel selection the session implements
`IDomainSource`. An active window implements `IWorkspaceData`, which combines
`IDomainSource`, `ITypeSource` and related label lookup. Record queries run
through the window’s `DbContext`. Account operations stay on the window.

The session shares one pending read per catalog and TypeX group. Pass
`refresh: true` to reload, including after an empty response. Overlapping
retries share one request. A failed refresh preserves the last valid
snapshot. The window filters domains to its channel and rejects results
after closure.

### Usage example

Supply a signed-in controller after schema synchronization. Load domains
before selecting a channel so the controller can validate the choice.

```dart
import 'package:jcore/metax.dart';

Future<JuxWindow> openChannel(JuxAppController app, int channelId) async {
  if (app.stage != JuxAppStage.selectingScope ||
      app.scope != WorkspaceScope.channel) {
    throw StateError('The app is not ready for channel selection.');
  }
  final session = app.data!;
  await session.getDomains();
  if (!session.allows(channelId)) throw StateError('Unavailable channel.');
  app.selectChannel(channelId);
  return app.window() ?? (throw StateError(app.error ?? 'Cannot open window.'));
}
```

### Integration with AIX Platform

The MetaX module connects native Flutter applications to the AIX platform:

- **ApiGateway**: HTTP transport to AIXHub for authentication and schema sync
- **SessionQueryService** routes DbContext queries to AIXHub QueryX endpoints.
- **WorkspaceSchema**: Synced workspace, surface, and panel definitions
- **FieldRules**: Metadata-driven validation from FieldX definitions

## Verification

```bash
./verify_jcore.sh
```

The script runs the Dart analyzer and the test suite in
[`dart/test/jcore_test.dart`](dart/test/jcore_test.dart). Each successful check
prints one line. Failed checks print their command output.
