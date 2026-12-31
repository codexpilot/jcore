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

  test(
    'Carousel is selectable, valid as a default and limited to allowed modes',
    () {
      const carousel = CollectionViewMode.carousel;
      expect(CollectionViewMode.name(carousel), 'Carousel');
      final config = read({
        'modes': [1, carousel],
        'defaultMode': carousel,
      });
      expect(config.defaultMode, 4);
      expect(() => read({'defaultMode': carousel}), throwsFormatException);
      expect(
        () => read({
          'modes': [4, 4],
        }),
        throwsFormatException,
      );
      expect(
        () => read({
          'modes': [5],
        }),
        throwsFormatException,
      );
    },
  );

  test('Carousel fits one Bar without changing automatic list, grid or table selection', () {
    const resolver = CollectionLayoutResolver();
    final forced = resolver.resolveForced(
      visibleWidth: 210,
      barSpan: 160,
      inheritedCapacity: 1,
      allowedModes: [1, 4],
      forcedMode: 4,
    );
    expect(forced.isCarousel, isTrue);
    expect(forced.minimumBodyWidth, 210);
    for (final (bars, modes, expected) in const [
      (0.5, [1, 4], 1),
      (1, [4], 4),
      (1, [3, 4], 4),
      (1, [4, 1], 1),
      (2, [1, 2, 3, 4], 2),
      (6, [4, 1, 2, 3], 3),
    ]) {
      expect(
        resolver
            .resolveAuto(
              visibleWidth: bars * 160.0,
              barSpan: 160,
              allowedModes: modes,
            )
            .mode,
        expected,
      );
    }
  });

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
