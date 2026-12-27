import 'dart:convert';

import '../data/numeric.dart';
import '../model/data_model.dart';

const usesRust = false;

ComposedQueryResult decode(Object body, bool attachPagination) =>
    decodePortableQuery(body, attachPagination);

dynamic decodeJson(Object body) =>
    jsonDecode(body is String ? body : utf8.decode(body as List<int>));

String encode(Object? value) => switch (value) {
  BigInt() || Numeric() => value.toString(),
  List() => '[${value.map(encode).join(',')}]',
  Map<String, dynamic>() =>
    '{${value.entries.map((e) => '${jsonEncode(e.key)}:${encode(e.value)}').join(',')}}',
  _ => jsonEncode(value),
};

List<Map<String, dynamic>> collection(
  List<Map<String, dynamic>> source,
  List<String> fields,
  String needle,
  String? field,
  bool descending,
) {
  final result = [
    for (final row in source)
      if (needle.isEmpty ||
          fields.any(
            (key) =>
                row[key]?.toString().toLowerCase().contains(needle) == true,
          ))
        row,
  ];
  if (field != null) {
    result.sort((a, b) {
      final order = _compare(a[field], b[field]);
      if (order == 0) return _compare(a['i'], b['i']);
      return descending ? -order : order;
    });
  }
  return result;
}

int _compare(Object? a, Object? b) {
  if (a == b) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  if (a is Numeric && b is Numeric) return a.compareTo(b);
  if (a is BigInt && b is BigInt) return a.compareTo(b);
  if (a is num && b is num) return a.compareTo(b);
  return a.toString().toLowerCase().compareTo(b.toString().toLowerCase());
}
