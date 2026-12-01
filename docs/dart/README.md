# jcore for Dart

This package implements the jcore data layer in Dart. The repository package
root is dart; its package name remains jcore, and applications
continue to import package:jcore/jcore.dart.

data provides the data type registry, exact Numeric values, jsonc,
and data validation. jux, jsync, and implementations in other languages are
planned. They do not have placeholder packages or APIs here.

## Data type registry

DataTypeX uses `int` IDs in Dart. Use an ID such as `1` directly or use the
equivalent constant `DataType.smallint`.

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

const int smallintId = DataType.smallint; // 1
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
