import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  CollectionView read(Map<String, dynamic> options) => PanelDef.fromJson({
    'key': 'orders',
    'schemaVersion': 3,
    'uix': 10000,
    'title': 'Orders',
    'dataSchemaRef': 'orders',
    'fields': [
      {'key': 'n', 'label': 'Name', 'control': 'display'},
    ],
    'commands': [],
    'collectionView': {
      'modes': [1, 2, 3],
      'titleField': 'n',
      'supportingFields': [],
      ...options,
    },
  }).collectionView!;

  test('table scrolling defaults on and accepts either boolean per Panel', () {
    expect(read({}).tableHorizontalScroll, isTrue);
    for (final enabled in [true, false]) {
      final view = read({'tableHorizontalScroll': enabled});
      expect(view.tableHorizontalScroll, enabled);
      expect(view.isAuto, isTrue);
    }
  });

  test('invalid scrolling flags identify the Panel and property', () {
    for (final value in [null, 'false', 0, 1]) {
      expect(
        () => read({'tableHorizontalScroll': value}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('orders.collectionView.tableHorizontalScroll'),
          ),
        ),
      );
    }
  });
}
