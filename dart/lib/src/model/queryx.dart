/// Query operation metadata (mx.queryx table)
class QueryX {
  /// Query ID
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

  /// Provenance: 0=native, >0=copied, <0=imported
  final int f;

  /// Code (operation identifier)
  final String c;

  /// Target kind: system | table | model
  final String targetKind;

  /// Table ID (when targetKind='table')
  final int? tableId;

  /// Model ID (when targetKind='model')
  final int? modelId;

  /// Query type (TypeX Group 8: 500000-520001)
  final int qtx;

  /// Parent QueryX ID (0 = root, >0 = child operation)
  final int p;

  /// Designated component role (e.g., 'table_input', 'model_output')
  final String? role;

  /// Explicitly selected MapX dependencies
  final List<int> mapxIds;

  /// Use model schema (true) vs table schema (false) for output
  final bool modelOutput;

  /// Single record vs list
  final bool isSingle;

  /// Supports pagination
  final bool isPaged;

  /// Requires ID parameter
  final bool requiresId;

  /// Input field IDs
  final List<int>? inputFields;

  /// Output field IDs
  final List<int>? outputFields;

  /// SQLX template reference
  final int? sqlxId;

  /// Custom SQL binding
  final String? customSql;

  /// Default control parameters
  final Map<String, dynamic> defaultParams;

  const QueryX({
    required this.i,
    required this.d,
    required this.e,
    required this.a,
    required this.dxi,
    required this.n,
    required this.f,
    required this.c,
    this.targetKind = 'model',
    this.tableId,
    this.modelId,
    required this.qtx,
    this.p = 0,
    this.role,
    this.mapxIds = const [],
    this.modelOutput = false,
    this.isSingle = false,
    this.isPaged = false,
    this.requiresId = false,
    this.inputFields,
    this.outputFields,
    this.sqlxId,
    this.customSql,
    this.defaultParams = const {},
  });

  /// Query type category
  QueryTypeCategory get category {
    if (qtx >= 500000 && qtx <= 500001) return QueryTypeCategory.system;
    if (qtx >= 510000 && qtx <= 510001) return QueryTypeCategory.table;
    if (qtx >= 520000 && qtx <= 520001) return QueryTypeCategory.model;
    return QueryTypeCategory.unknown;
  }

  /// Is this a Get operation?
  bool get isGet => qtx % 2 == 0;

  /// Is this a Set operation?
  bool get isSet => qtx % 2 == 1;

  factory QueryX.fromJson(Map<String, dynamic> json) {
    return QueryX(
      i: json['i'] as int,
      d: json['d'] as int,
      e: json['e'] as int,
      a: json['a'] as int,
      dxi: json['dxi'] as int,
      n: json['n'] as String,
      f: json['f'] as int,
      c: json['c'] as String,
      targetKind: json['target_kind'] as String? ?? 'model',
      tableId: json['table_id'] as int?,
      modelId: json['model_id'] as int?,
      qtx: json['qtx'] as int,
      p: json['p'] as int? ?? 0,
      role: json['role'] as String?,
      mapxIds: (json['mapx_ids'] as List<dynamic>?)?.cast<int>() ?? const [],
      modelOutput: json['model_output'] as bool? ?? false,
      isSingle: json['is_single'] as bool? ?? false,
      isPaged: json['is_paged'] as bool? ?? false,
      requiresId: json['requires_id'] as bool? ?? false,
      inputFields: (json['input_fields'] as List<dynamic>?)?.cast<int>(),
      outputFields: (json['output_fields'] as List<dynamic>?)?.cast<int>(),
      sqlxId: json['sqlx_id'] as int?,
      customSql: json['custom_sql'] as String?,
      defaultParams: (json['default_params'] as Map<String, dynamic>?) ?? const {},
    );
  }

  Map<String, dynamic> toJson() => {
    'i': i,
    'd': d,
    'e': e,
    'a': a,
    'dxi': dxi,
    'n': n,
    'f': f,
    'c': c,
    'target_kind': targetKind,
    if (tableId != null) 'table_id': tableId,
    if (modelId != null) 'model_id': modelId,
    'qtx': qtx,
    'p': p,
    if (role != null) 'role': role,
    'mapx_ids': mapxIds,
    'model_output': modelOutput,
    'is_single': isSingle,
    'is_paged': isPaged,
    'requires_id': requiresId,
    if (inputFields != null) 'input_fields': inputFields,
    if (outputFields != null) 'output_fields': outputFields,
    if (sqlxId != null) 'sqlx_id': sqlxId,
    if (customSql != null) 'custom_sql': customSql,
    'default_params': defaultParams,
  };

  @override
  String toString() => 'QueryX(i=$i, n=$n, c=$c, category=$category)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QueryX && runtimeType == other.runtimeType && i == other.i;

  @override
  int get hashCode => i.hashCode;
}

enum QueryTypeCategory {
  system, // 500000-500001
  table, // 510000-510001
  model, // 520000-520001
  unknown,
}
