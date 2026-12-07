# Metadata descriptor

`Metadata` describes one item, such as a model, a table, or a field. It is an
immutable Dart class available from `package:jcore/jcore.dart`.

| Property | Dart type | Meaning |
| --- | --- | --- |
| `i` | `int` | ID of the item described |
| `c` | `String` | Code of the item described |
| `n` | `String` | Display name |
| `t` | `int` | Required TypeX catalog ID that classifies the item |
| `p` | `int` | Required parent ID |
| `dt` | `int?` | DataTypeX ID of the item's value, when applicable |

| TypeX range for `t` | Source | `p` | `dt` |
| --- | --- | --- | --- |
| `300000–399999` | `ModelX.mtx` | `0` | `0` |
| `400000–499999` | `FieldX.ftx` | `FieldX.mxi`, the owning `ModelX.i` | `FieldX.dt` |

`Metadata.fromModelX` sets the model's `p` and `dt` to zero.
`Metadata.fromFieldX` copies the owning model ID and value type from the field.
For a FieldX descriptor, `dt: 0` is the Boolean value type.

```dart
import 'package:jcore/jcore.dart';

final model = Metadata(i: 104, c: 'modelx', n: 'ModelX', t: 300000, p: 0);
final nameField = Metadata(
  i: 400006,
  c: 'n',
  n: 'Name',
  t: 400000,
  p: model.i,
  dt: 10000,
);
```

The [query response contract](query-response-contract.md) defines how results
carry metadata. Binding this descriptor to the response is a separate
integration step.

See the [field type catalog](../reference/field-types.md) and
[DataTypeX registry](README.md#data-type-registry) for type IDs.
