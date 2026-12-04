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
