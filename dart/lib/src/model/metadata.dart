/// An immutable descriptor for one item.
final class Metadata {
  /// Creates a descriptor with a TypeX classification.
  const Metadata({
    required this.i,
    required this.c,
    required this.n,
    required this.t,
    required this.p,
    this.dt,
  });

  /// The ID of the item described.
  final int i;

  /// The code of the item described.
  final String c;

  /// The display name of the item described.
  final String n;

  /// The TypeX catalog ID that classifies the item.
  final int t;

  /// The ID of the parent described by another descriptor.
  final int p;

  /// The DataTypeX ID of the item's value, when applicable.
  final int? dt;
}
