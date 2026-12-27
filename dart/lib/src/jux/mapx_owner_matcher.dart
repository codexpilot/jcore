import '../processing/backend.dart' as engine;

/// Applies MapX scope and typed option membership for one metadata record.
///
/// Container identifiers overlap numerically across metadata tables, so the
/// owner kind is part of every endpoint match.
abstract final class MapXOwnerMatcher {
  static bool references(
    Map<String, dynamic> row,
    Object selected,
    String ownerKind, {
    Object? parentId,
    Iterable<Object> explicitMapIds = const [],
  }) {
    final code = int.tryParse('${row['mpx']}');
    final scope = code == null ? 0 : (code ~/ 10000) % 10;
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
      'model' => switch (scope) {
        2 || 9 => x1,
        5 => x1 || x2,
        7 => x2,
        _ => false,
      },
      'table' => switch (scope) {
        1 || 7 || 8 => x1,
        4 => x1 || x2 || (code == 941300 && '$bridge' == '$selected'),
        _ => false,
      },
      'query' => switch (scope) {
        3 => x1,
        6 => x1 || x2,
        8 || 9 => x2,
        _ => false,
      },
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
