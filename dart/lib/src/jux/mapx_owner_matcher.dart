import '../processing/backend.dart' as engine;

/// Applies MapX scope and typed option membership for one metadata record.
///
/// Container identifiers overlap numerically across metadata tables, so the
/// owner kind is part of every endpoint match.
abstract final class MapXOwnerMatcher {
  static (String, String?)? _containers(int? code) =>
      switch (code == null ? null : code ~/ 10000) {
        91 => ('table', null),
        92 => ('model', null),
        93 => ('query', null),
        94 => ('table', 'table'),
        95 => ('model', 'model'),
        96 => ('query', 'query'),
        97 => ('table', 'model'),
        98 => ('table', 'query'),
        99 => ('model', 'query'),
        _ => null,
      };

  /// Stable diagram keys include the container kind. Single-owner rules
  /// have no connection, and the original rule ID remains the selection.
  static (String, String)? diagramEndpoints(Map<String, dynamic> row) {
    final kinds = _containers(int.tryParse('${row['mpx']}'));
    if (kinds == null || kinds.$2 == null) return null;
    final first = BigInt.tryParse('${row['x1']}');
    final second = BigInt.tryParse('${row['x2']}');
    if (first == null ||
        first <= BigInt.zero ||
        second == null ||
        second <= BigInt.zero) {
      return null;
    }
    const names = {'table': 'TableX', 'model': 'ModelX', 'query': 'QueryX'};
    return ('${names[kinds.$1]} $first', '${names[kinds.$2]} $second');
  }

  static bool references(
    Map<String, dynamic> row,
    Object selected,
    String ownerKind, {
    Object? parentId,
    Iterable<Object> explicitMapIds = const [],
  }) {
    final code = int.tryParse('${row['mpx']}');
    final kinds = _containers(code);
    final x1 = '${row['x1']}' == '$selected';
    final x2 = '${row['x2']}' == '$selected';
    final first = parentId != null && '${row['x1']}' == '$parentId';
    final second = parentId != null && '${row['x2']}' == '$parentId';
    final options = _object(row['options']);
    final bridge = options?['bridge_table'];
    if (ownerKind == 'query' &&
        explicitMapIds.any((id) => '$id' == '${row['i']}')) {
      return true;
    }
    return switch (ownerKind) {
      'model' || 'table' || 'query' =>
        (kinds?.$1 == ownerKind && x1) ||
            (kinds?.$2 == ownerKind && x2) ||
            (ownerKind == 'table' &&
                code == 941300 &&
                '$bridge' == '$selected'),
      'field' => switch (code) {
        920000 ||
        992000 ||
        992100 => first && _arrayContains(options?['fields'], selected),
        953000 => _mapArrayContains(options?['field_pairs'], [
          if (first) 'x1_field',
          if (second) 'x2_field',
        ], selected),
        973000 =>
          second &&
              _mapArrayContains(options?['pairs'], const ['field'], selected),
        _ => false,
      },
      'column' => switch (code) {
        910000 => first && _arrayContains(options?['columns'], selected),
        940200 || 941000 || 941100 || 941200 => _mapArrayContains(
          options?['column_pairs'],
          [if (first) 'x1_column', if (second) 'x2_column'],
          selected,
        ),
        941300 => _mapArrayContains(options?['bridge_pairs'], [
          if (first) 'x1_column',
          if (second) 'x2_column',
          if (bridge != null && '$bridge' == '$parentId') ...[
            'bridge_x1_column',
            'bridge_x2_column',
          ],
        ], selected),
        973000 =>
          first &&
              _mapArrayContains(options?['pairs'], const ['column'], selected),
        982200 => first && '${options?['column']}' == '$selected',
        _ => false,
      },
      _ => false,
    };
  }

  static Map<String, dynamic>? _object(Object? value) {
    if (value is String) {
      try {
        final decoded = engine.decodeJson(value);
        return decoded is Map<String, dynamic> ? decoded : null;
      } on FormatException {
        return null;
      }
    }
    return value is Map<String, dynamic> ? value : null;
  }

  static bool _arrayContains(Object? values, Object selected) {
    return values is List && values.any((value) => '$value' == '$selected');
  }

  static bool _mapArrayContains(
    Object? values,
    List<String> fields,
    Object selected,
  ) {
    return values is List &&
        values.any(
          (entry) =>
              entry is Map &&
              fields.any((field) => '${entry[field]}' == '$selected'),
        );
  }
}
