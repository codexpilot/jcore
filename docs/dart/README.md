# jcore for Dart

This package implements the jcore framework in Dart with three main modules:
- **data**: Data type registry, exact Numeric values, DbContext, and data operations
- **metax**: AIX metadata schema models (the 10 canonical MetaX types)
- **jux**: UI/UX framework with reactive ViewModels

The repository package root is `dart/`; its package name is `jcore`. Applications
import `package:jcore/jcore.dart` for all modules, or individual modules as needed.

## Modules

### MetaX Schema Models

Import `package:jcore/metax.dart` for the AIX MetaX schema definitions:

```dart
import 'package:jcore/metax.dart';

// Use schema models
final model = ModelX(i: 1, c: 'CUST', n: 'Customer');
final field = FieldX(i: 101, fpi: 1, c: 'name', n: 'Name');
```

The metax module provides:
- DomainX, TypeG, TypeX (domain and type catalog)
- TableX, ColumnX (physical schema)
- ModelX, FieldX (logical schema)  
- QueryX, ParamX, SqlX (query operations)
- MapX (unified registry for constraints and relationships)

### Data Operations

Import `package:jcore/data.dart` for data operations:

```dart
import 'package:jcore/data.dart';

// Use DbContext and type registry
final ctx = DbContext();
print(DataTypeRegistry.nameOf(1)); // SMALLINT
```

### UI Framework

Import `package:jcore/jux.dart` for ViewModels and UI definitions.

#### Bar layout requests

[`IBar`](../../dart/lib/src/jux/bar.dart) describes an item's space within
its parent. Workspace, Surface, Panel, Control and field definitions accept an
optional `bar` object. The shared `Bar` type carries the request through schema
loading. MJUX is responsible for rendering it.

```dart
import 'package:jcore/jcore.dart';

void main() {
  final IBar editor = Bar(
    minCol: 2,
    weight: Numeric('1.5'),
    alignment: (horizontal: BarAlign.start, vertical: BarAlign.stretch),
    anchor: {BarAnchor.top, BarAnchor.bottom},
  );
  final workspace = WorkspaceBar(dock: DockBar(span: Numeric('50')));
  assert(editor.minimumExtentDp == Numeric('320'));
  assert(workspace.capacityFor(640, sideDock: true) == 3);
  assert(workspace.capacityFor(640) == 4);
}
```

`span` is the size of one unit in logical pixels (dp). Content defaults to
160 dp. `minCol` counts whole units and defaults to one. Panels require at
least two units and default to two even when metadata omits `bar`.
The editor above needs at least 2 × 160 = 320 dp. A positive `weight`
shares surplus space proportionally. Panels have no fixed maximum.
The default weight is zero.

Use `keep` (the default) to stay in the row, `wrap` to move the item to
another row or `collapse` to yield space. Only collapsible items can set
`collapseOrder`, a nonnegative integer, with lower values first. Alignment
positions content inside the space. Anchors attach the item to parent edges.
`Bar.toJson()` writes exact decimals as strings. `Bar.fromJson` also accepts
JSON numbers.

[`WorkspaceBar`](../../dart/lib/src/jux/workspace_bar.dart) allows side
docking only when the unrounded window width exceeds `minWidthForSideDock`
(375 dp by default). Its [`DockBar`](../../dart/lib/src/jux/dock_bar.dart)
sets the fixed navigation thickness. `dock.span` defaults to 50 dp, measured
as width on either side or height at the bottom. The dock uses one unit,
zero weight and `keep` behaviour. `WorkspaceDef.bar` supplies these defaults
when metadata omits the bar.

```json
{
  "bar": {
    "span": 160,
    "minWidthForSideDock": 375,
    "dock": { "span": 50 }
  }
}
```

`capacityFor(width, sideDock: true)` counts whole bars after horizontal
insets and the effective dock. A blocked side dock uses the bottom layout.
Windows below 600 dp have room for at most two bars. Wider windows use all
the units that fit. The result is capacity, independent of the number of
Panels that a Surface chooses to display. MJUX still owns dock preferences,
Flutter measurement and rendering.

#### Surface layout catalog

[`SurfaceLayoutDefinition.standard`](../../dart/lib/src/jux/surface_layout.dart)
exposes thirteen arrangements through `SurfaceLayoutKind`. Each definition names
the Panel slots and describes column minimums, surplus weights and vertical
stacks. In the major/minor layout, the minor column has zero surplus weight
so the major Panel receives all unused width. The weighted triples use
`left`, `center` and `right` slots. Their minimums and surplus weights match
the major position in each layout (L3A 3:2:2, L3B 2:3:2 and L3C 2:2:3).

L3D and L3E use `left`, `rightTop` and `rightBottom` with 3:2 and 2:3
column shares respectively. L3F mirrors L3D at 2:3 and L3G mirrors L3E at
3:2. Both use `leftTop`, `leftBottom` and `right`. L4A stacks both columns
in an equal grid. All five layouts set `fixedEqualRows`.
L4 retains its adjustable center stack.

Hosts bind Panels to geometry slots and supply stable logical identities for
routes and accessibility targets. MJUX renders the arrangement with
`JuxSurfaceLayout`.

## Data type registry

Use DataTypeX IDs directly as Dart integers. For example, `1` identifies `SMALLINT`.

| Type | ID | Notes |
| --- | ---: | --- |
| BOOLEAN | 0 | |
| SMALLINT / INT16 | 1 | Signed range: -32768 to 32767 |
| INT32 | 2 | |
| INT64 | 3 | |
| DATETIME | 4 | |
| TIME | 5 | |
| UUID | 6 | |
| JSONB | 7 | |
| BINARY | 8 | PostgreSQL `bytea` |
| TEXT | 10000 | Unlimited length |
| NUMERIC | 20000 | Unlimited precision and scale |

Parameterized IDs:

- `NUMERIC(p,s)` uses `20000 + p * 100 + s`, with precision 1–99 and scale
  0–precision.
- `TEXT(n)` uses `10000 + n`, with length 1–9999.

~~~dart
import 'package:jcore/jcore.dart';

const smallintId = 1;
final int? aliasId = DataTypeRegistry.fromName('INT16'); // 1
final decimalId = DataTypeRegistry.encodeNumeric(precision: 10, scale: 2); // 21002
final titleId = DataTypeRegistry.encodeText(length: 100); // 10100

assert(aliasId == smallintId);
print(DataTypeRegistry.nameOf(smallintId)); // SMALLINT
print(DataTypeRegistry.isValid(decimalId)); // true
print(DataTypeRegistry.postgresType(decimalId)); // numeric(10,2)
print(DataTypeRegistry.postgresType(titleId)); // varchar(100)
~~~

`DataTypeRegistry.types` lists base IDs as `List<int>`. Registry lookups by
name or PostgreSQL type return `int?`. Use the registry to validate IDs and
encode or decode parameterized types.

## Numeric and jsonc

Numeric stores a BigInt coefficient and decimal scale. It supports exact
addition, subtraction, multiplication, and comparison. Its explicit
Numeric.fromString(value, scale) constructor preserves the requested scale;
it pads shorter fractional parts and truncates excess digits to retain the
existing AIX behavior.

When a Numeric is encoded by jsonc, numeric-string modes emit a decimal
string. Plain-number modes emit a JSON number, which downstream runtimes may
round. Choose a numeric-string mode when the decimal value must remain exact
on the wire.

## Install

For a local checkout beside an application:

~~~yaml
dependencies:
  jcore:
    path: ../jcore/dart
~~~

For a Git dependency:

~~~yaml
dependencies:
  jcore:
    git:
      url: https://github.com/codexpilot/jcore.git
      ref: main
      path: dart
~~~

The Git dependency path is usable once the repository revision containing
this package layout is available at the selected ref.

## Verify

Run from this directory:

~~~bash
dart test
dart analyze --fatal-infos
~~~

See the [architecture overview](../architecture/README.md) for the
planned data, jux, and jsync boundaries.
