# Metadata descriptor

`Metadata` describes one item, such as a model, a table, or a field. It is an
immutable Dart class available from `package:jcore/jcore.dart`.

| Property | Dart type | Meaning |
| --- | --- | --- |
| `i` | `int` | ID of the item described |
| `c` | `String` | Code of the item described |
| `n` | `String` | Display name |
| `type` | `int` | Required TypeX catalog ID that classifies the item |
| `dt` | `int?` | DataTypeX ID of the item's value, when applicable |

This example describes the ModelX Name field. Its ID is `400006`, its TypeX
classification is an input-output field (`400000`), and its value type is
unlimited text (`10000`).

```dart
import 'package:jcore/jcore.dart';

const nameField = Metadata(
  i: 400006,
  c: 'n',
  n: 'Name',
  type: 400000,
  dt: 10000,
);
```

The [query response contract](query-response-contract.md) defines how results
carry metadata. Binding this descriptor to the response is a separate
integration step.

See the [field type catalog](../reference/field-types.md) and
[DataTypeX registry](README.md#data-type-registry) for the example's type IDs.
