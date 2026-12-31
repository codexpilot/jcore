# JCore

JCore is the core Dart/Flutter library providing state management, data access, and MetaX integration for AIX applications.

## Overview

JCore provides:
- **MetaX API Gateway:** Authentication, domain selection, and metadata operations
- **JUX Framework:** Workspace and surface controllers for UI state management
- **Data Context:** Database interaction and query execution
- **State Management:** Collection view preferences, workspace state, and session handling

## SurfaceX layouts and Collection PanelX

A SurfaceX can assign any panel to the full-width `top` slot. L3H uses
`major` then `minor` below it, L3I reverses those columns, and L3J uses
equal `first` and `second` columns. The respective minima are 5, 5 and 4
Bars. Declare `heights.top.minimumDp` for the top row. Keep placement keys
stable when mapping those panels to L1 or another layout.

The [Collection view definition](lib/src/jux/collection_view.dart) accepts
List (1), Grid (2), Table (3) and Carousel (4). A carousel has a one-Bar
content minimum. Auto chooses the widest allowed view that fits and prefers
List when both one-Bar views are available. Include `4` in `modes` to offer
Carousel and set `defaultMode` to `4` to start there.

## Setup

Use the full JCore checkout. Native builds require [Rustup](https://rustup.rs/)
and the platform's usual development tools. The [build hook](hook/build.dart)
builds and bundles the [native Rust client](../rust/client/README.md) automatically.
Web builds for portable consumers use Dart. AIX clients that use JDX or JDB require the [Rust-only application policy](../rust/client/README.md#rust-only-applications). After updating JCore, resolve dependencies
and do a full rebuild once to include the native library.

Run the following from the `dart/` directory.

```bash
flutter pub get
flutter analyze
flutter test
```

## Recent Changes

See [CHANGELOG.md](CHANGELOG.md) for detailed changes.

### Latest Updates
- ✅ Collection view preference storage with automatic initialization
- ✅ Fixed authorization header propagation in `selectDomain()`
- ✅ Added 7 unit tests for preference behavior
- ✅ Performance improvements to prevent unnecessary panel rebuilds

## Architecture

| Component | Purpose |
|-----------|---------|
| `lib/src/metax/` | MetaX API client and authentication |
| `lib/src/jux/` | Workspace and surface controllers |
| `lib/src/db/` | Database context and query execution |
| `test/` | Unit and integration tests |

## Documentation

- [DbContext Explained](docs/db_context_explained.md)
- [DbContext Caching & Logging](docs/db_context_cache_logging.md)
- [Class Diagrams](docs/db_context_class_diagram.md)

## Dependencies

JCore integrates with:
- **AIXHub:** MetaX metadata API server (Rust)
- **MJUX:** Shared Flutter UI components
- **PostgreSQL:** Database backend via AIXHub

## Testing

Run all tests:
```bash
flutter test
```

Run specific test suites:
```bash
flutter test test/jux/collection_view_preference_test.dart
flutter test test/metax/
```

## Integration

Import JCore in your Flutter application:

```dart
import 'package:jcore/jcore.dart';
```

See ContextStudio for a complete implementation example.
