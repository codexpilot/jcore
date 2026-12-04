/// MapX: unified registry for constraints, relationships, and value mappings
class MapX {
  /// MapX ID
  final int i;

  /// Last edit timestamp
  final int d;

  /// Editor user ID
  final int e;

  /// Active status
  final int a;

  /// Domain ID
  final int dxi;

  /// Display name
  final String n;

  /// Code (unique identifier)
  final String c;

  /// MapX operation type (TypeX Group 12)
  final int mpx;

  /// First container ID (TableX, ModelX, or QueryX)
  final int x1;

  /// Second container ID (for two-container scopes, 0 otherwise)
  final int x2;

  /// Rule-specific options (typed ColumnX, FieldX, ParamX, and rule values)
  final Map<String, dynamic> options;

  /// Provenance: 0=native, >0=copied, <0=imported
  final int f;

  const MapX({
    required this.i,
    required this.d,
    required this.e,
    required this.a,
    required this.dxi,
    required this.n,
    required this.c,
    required this.mpx,
    required this.x1,
    this.x2 = 0,
    this.options = const {},
    this.f = 0,
  });

  factory MapX.fromJson(Map<String, dynamic> json) {
    return MapX(
      i: json['i'] as int,
      d: json['d'] as int,
      e: json['e'] as int,
      a: json['a'] as int,
      dxi: json['dxi'] as int,
      n: json['n'] as String,
      c: json['c'] as String,
      mpx: json['mpx'] as int,
      x1: json['x1'] as int,
      x2: (json['x2'] as int?) ?? 0,
      options: (json['options'] as Map<String, dynamic>?) ?? const {},
      f: (json['f'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'i': i,
      'd': d,
      'e': e,
      'a': a,
      'dxi': dxi,
      'n': n,
      'c': c,
      'mpx': mpx,
      'x1': x1,
      'x2': x2,
      'options': options,
      'f': f,
    };
  }

  @override
  String toString() => 'MapX(i: $i, c: $c, n: $n, mpx: $mpx)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapX && runtimeType == other.runtimeType && i == other.i;

  @override
  int get hashCode => i.hashCode;
}
