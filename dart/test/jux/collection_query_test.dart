import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  const fields = ['i', 'n', 'count'];
  final rows = <Map<String, dynamic>>[
    {'i': BigInt.parse('9007199254740993'), 'n': 'Tea', 'count': 10},
    {'i': BigInt.parse('9007199254740992'), 'n': 'tea', 'count': 2},
    {'i': BigInt.one, 'n': 'Water', 'count': 0, 'private': 'Tea'},
  ];
  test(
    'filter and sort only use declared fields and leave cache order intact',
    () {
      const query = CollectionQuery(filter: ' TEA ', sortBy: 'n');
      expect(query.apply(rows, fields), [rows[1], rows[0]]);
      expect(
        const CollectionQuery(sortBy: 'private').apply(rows, fields),
        same(rows),
      );
      expect(const CollectionQuery().apply(rows, fields), same(rows));
      expect(rows.first['count'], 10);
    },
  );
  test('sort is numeric for counts and exact for large IDs', () {
    const query = CollectionQuery(sortBy: 'count');
    expect(query.apply(rows, fields), [rows[2], rows[1], rows[0]]);
    expect(query.withSort('i', descending: true).apply(rows, fields), rows);
    expect(query.withSort(null).apply(rows, fields), same(rows));
  });
  test('filter and order reset paging, retaining each other', () {
    const query = CollectionQuery(
      filter: 't',
      sortBy: 'n',
      descending: true,
      page: 2,
    );
    final filtered = query.withFilter('water');
    expect(filtered.page, 0);
    expect(filtered.sortBy, 'n');
    expect(filtered.descending, isTrue);
    final sorted = query.withSort('count');
    expect(sorted.filter, 't');
    expect(sorted.page, 0);
    expect(sorted.descending, isFalse);
  });
  test(
    'page bounds stay valid after result shrinkage, including no matches',
    () {
      const query = CollectionQuery(page: 1);
      for (final (total, start, end, last) in [
        (41, 20, 40, 2),
        (40, 20, 40, 1),
        (23, 20, 23, 1),
        (20, 0, 20, 0),
        (0, 0, 0, 0),
      ]) {
        final page = CollectionPage(query, total);
        expect(page.lastPage, last);
        expect((page.start, page.end), (start, end));
        expect(page.query.page, start ~/ CollectionQuery.pageSize);
      }
      expect(CollectionPage(query.atPage(-1), 23).start, 0);
    },
  );
}
