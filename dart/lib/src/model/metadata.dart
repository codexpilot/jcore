import 'fieldx.dart';
import 'modelx.dart';

/// An immutable descriptor for one item.
final class Metadata {
  /// Creates a descriptor with a TypeX classification.
  ///
  /// ModelX descriptors require [p] and [dt] to be zero. An omitted [dt]
  /// defaults to zero for a ModelX type. FieldX descriptors require a
  /// positive ModelX ID for [p].
  Metadata({
    required this.i,
    required this.c,
    required this.n,
    required this.t,
    required this.p,
    int? dt,
  }) : dt = dt ?? (_isModelType(t) ? 0 : null) {
    if (_isModelType(t) && (p != 0 || this.dt != 0)) {
      throw ArgumentError('ModelX metadata requires p and dt to be 0.');
    }
    if (_isFieldType(t) && p <= 0) {
      throw ArgumentError.value(p, 'p', 'Expected a positive ModelX ID.');
    }
  }

  /// Creates a descriptor from a ModelX record.
  factory Metadata.fromModelX(ModelX model) {
    if (!_isModelType(model.mtx)) {
      throw ArgumentError.value(
        model.mtx,
        'model.mtx',
        'Expected a ModelX type.',
      );
    }
    return Metadata(i: model.i, c: model.c, n: model.n, t: model.mtx, p: 0);
  }

  /// Creates a descriptor from a FieldX record and its owning ModelX ID.
  factory Metadata.fromFieldX(FieldX field) {
    if (!_isFieldType(field.ftx)) {
      throw ArgumentError.value(
        field.ftx,
        'field.ftx',
        'Expected a FieldX type.',
      );
    }
    return Metadata(
      i: field.i,
      c: field.c,
      n: field.n,
      t: field.ftx,
      p: field.mxi,
      dt: field.dt,
    );
  }

  /// The ID of the item described.
  final int i;

  /// The code of the item described.
  final String c;

  /// The display name of the item described.
  final String n;

  /// The TypeX catalog ID that classifies the item.
  final int t;

  /// The parent ID, zero for ModelX and the owning ModelX ID for FieldX.
  final int p;

  /// The value's DataTypeX ID, or zero for a ModelX descriptor.
  final int? dt;

  /// Whether [t] belongs to the ModelX TypeX range.
  bool get isModelX => _isModelType(t);

  /// Whether [t] belongs to the FieldX TypeX range.
  bool get isFieldX => _isFieldType(t);

  static bool _isModelType(int t) => t >= 300000 && t <= 399999;

  static bool _isFieldType(int t) => t >= 400000 && t <= 499999;
}
