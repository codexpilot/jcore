/// Presentation over a complete, authorized collection. The server's cursor
/// and page size belong to DbContext and are independent of this page.
final class CollectionQuery {
  const CollectionQuery({
    this.filter = '',
    this.sortBy,
    this.descending = false,
    this.page = 0,
  });

  static const pageSize = 20;
  final String filter;
  final String? sortBy;
  final bool descending;
  final int page;

  CollectionQuery withFilter(String text) =>
      CollectionQuery(filter: text, sortBy: sortBy, descending: descending);
  CollectionQuery withSort(String? field, {bool descending = false}) =>
      CollectionQuery(filter: filter, sortBy: field, descending: descending);
  CollectionQuery atPage(int index) => CollectionQuery(
    filter: filter,
    sortBy: sortBy,
    descending: descending,
    page: index,
  );

  /// Only fields declared by the panel participate, including when switching
  /// between two bodies that display different subsets of the same fields.
  List<Map<String, dynamic>> apply(
    List<Map<String, dynamic>> source,
    Iterable<String> fields,
  ) {
    final needle = filter.trim().toLowerCase();
    final field = sortBy;
    final sorted = field != null && fields.contains(field);
    if (needle.isEmpty && !sorted) return source;
    final result = [
      for (final row in source)
        if (needle.isEmpty ||
            fields.any(
              (key) =>
                  row[key]?.toString().toLowerCase().contains(needle) == true,
            ))
          row,
    ];
    if (sorted) {
      result.sort((a, b) {
        final order = _compare(a[field], b[field]);
        if (order == 0) return _compare(a['i'], b['i']);
        return descending ? -order : order;
      });
    }
    return List.unmodifiable(result);
  }

  static int _compare(Object? a, Object? b) {
    if (a == b) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    if (a is BigInt && b is BigInt) return a.compareTo(b);
    if (a is num && b is num) return a.compareTo(b);
    return a.toString().toLowerCase().compareTo(b.toString().toLowerCase());
  }
}

/// The effective page may shrink after a refresh or an edit.
final class CollectionPage {
  CollectionPage(CollectionQuery requested, this.total)
    : query = requested.atPage(requested.page.clamp(0, _lastPage(total)));

  static int _lastPage(int total) =>
      total == 0 ? 0 : (total - 1) ~/ CollectionQuery.pageSize;

  final CollectionQuery query;
  final int total;
  int get lastPage => _lastPage(total);
  int get start => query.page * CollectionQuery.pageSize;
  int get end => (start + CollectionQuery.pageSize).clamp(0, total);
}
