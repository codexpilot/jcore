import '../processing/backend.dart' as engine;

/// Presentation over a complete, authorized collection. The server's cursor
/// and page size belong to DbContext and are independent of this page.
final class CollectionQuery {
  const CollectionQuery({
    this.filter = '',
    this.filterField,
    this.sortBy,
    this.descending = false,
    this.page = 0,
  });

  static const pageSize = 20;
  final String filter;
  final String? filterField, sortBy;
  final bool descending;
  final int page;

  CollectionQuery withFilter(String text) => CollectionQuery(
    filter: text,
    filterField: filterField,
    sortBy: sortBy,
    descending: descending,
  );
  CollectionQuery forField(String? field) => CollectionQuery(
    filter: filter,
    filterField: field,
    sortBy: sortBy,
    descending: descending,
  );
  CollectionQuery withSort(String? field, {bool descending = false}) =>
      CollectionQuery(
        filter: filter,
        filterField: filterField,
        sortBy: field,
        descending: descending,
      );
  CollectionQuery atPage(int index) => CollectionQuery(
    filter: filter,
    filterField: filterField,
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
    if (filterField != null && !fields.contains(filterField)) return const [];
    final field = sortBy;
    final sorted = field != null && fields.contains(field);
    if (needle.isEmpty && !sorted) return source;
    return List.unmodifiable(
      engine.collection(
        source,
        filterField == null ? fields.toList(growable: false) : [filterField!],
        needle,
        sorted ? field : null,
        descending,
      ),
    );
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
