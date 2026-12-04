/// Query parameter metadata (mx.paramx table)
class ParamX {
  /// Parameter ID
  final int i;

  /// Last edit timestamp
  final int d;

  /// Editor user ID
  final int e;

  /// Active status
  final int a;

  /// Domain ID
  final int dxi;

  /// Provenance: 0=native, >0=copied, <0=imported
  final int f;

  /// Query ID (references queryx.i)
  final int qxi;

  /// Display name
  final String n;

  /// Code (unique within query)
  final String c;

  /// Parameter Type (TypeX Group 9: determines parameter purpose - control vs data)
  final int ptx;

  /// Data type (TypeX Group 3: actual value type)
  final int dt;

  /// Parameter flow direction
  final String direction;

  /// Required flag
  final bool req;

  /// Flexible parameter metadata (validation rules, defaults, etc.)
  final Map<String, dynamic> metadata;

  const ParamX({
    required this.i,
    required this.d,
    required this.e,
    required this.a,
    required this.dxi,
    required this.f,
    required this.qxi,
    required this.n,
    required this.c,
    this.ptx = 600100,
    required this.dt,
    this.direction = 'input',
    this.req = false,
    this.metadata = const {},
  });

  factory ParamX.fromJson(Map<String, dynamic> json) {
    return ParamX(
      i: json['i'] as int,
      d: json['d'] as int,
      e: json['e'] as int,
      a: json['a'] as int,
      dxi: json['dxi'] as int,
      f: json['f'] as int,
      qxi: json['qxi'] as int,
      n: json['n'] as String,
      c: json['c'] as String,
      ptx: json['ptx'] as int? ?? 600100,
      dt: json['dt'] as int,
      direction: json['direction'] as String? ?? 'input',
      req: json['req'] as bool? ?? false,
      metadata: (json['metadata'] as Map<String, dynamic>?) ?? const {},
    );
  }

  Map<String, dynamic> toJson() => {
    'i': i,
    'd': d,
    'e': e,
    'a': a,
    'dxi': dxi,
    'f': f,
    'qxi': qxi,
    'n': n,
    'c': c,
    'ptx': ptx,
    'dt': dt,
    'direction': direction,
    'req': req,
    'metadata': metadata,
  };

  @override
  String toString() => 'ParamX(i=$i, n=$n, c=$c, req=$req)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParamX && runtimeType == other.runtimeType && i == other.i;

  @override
  int get hashCode => i.hashCode;
}
