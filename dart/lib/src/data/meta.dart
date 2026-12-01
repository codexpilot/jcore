/// A model's identity and field schemas.
final class Meta {
  /// Creates metadata for a model.
  const Meta({
    required this.i,
    required this.d,
    required this.c,
    required this.n,
    required this.mtx,
    this.txis = const [],
    this.schema = const [{}],
  });

  /// The ModelX ID.
  final int i;

  /// The ModelX last-edit timestamp in epoch milliseconds.
  final int d;

  /// The model code.
  final String c;

  /// The model display name.
  final String n;

  /// The ModelX type ID.
  final int mtx;

  /// The IDs of the linked TableX records.
  final List<int> txis;

  /// The root field schema followed by one field schema per component.
  ///
  /// Each map is keyed by FieldX ID.
  final List<Map<int, MetaField>> schema;
}

/// The data properties of a field in a model schema.
final class MetaField {
  /// Creates the metadata for a field.
  const MetaField({
    required this.c,
    required this.n,
    required this.dtxi,
    this.fk = false,
  });

  /// The field code.
  final String c;

  /// The field display name.
  final String n;

  /// The data type ID from `FieldX.dt`.
  final int dtxi;

  /// Whether the field represents a foreign key.
  final bool fk;
}
