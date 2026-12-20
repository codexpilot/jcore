import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  test('catalog defines six immutable, generic Panel arrangements', () {
    final catalog = SurfaceLayoutDefinition.standard;
    expect(catalog.map((layout) => layout.kind), SurfaceLayoutKind.values);
    expect(catalog.map((layout) => layout.slotKeys.length), [1, 2, 2, 3, 3, 4]);
    expect(
      catalog.every(
        (layout) => layout.slotKeys.toSet().length == layout.slotKeys.length,
      ),
      isTrue,
    );
    for (final layout in catalog) {
      expect(
        () => layout.slotKeys.add('route-identity'),
        throwsUnsupportedError,
      );
    }
  });

  test('dual major/minor fixes minor while major receives surplus', () {
    final layout = SurfaceLayoutDefinition.forKind(
      SurfaceLayoutKind.dualMajorMinor,
    );
    expect(layout.slotKeys, ['major', 'minor']);
    expect(layout.columns.map((column) => column.minCol), [2, 2]);
    expect(layout.columns.map((column) => column.weight), [1, 0]);
  });

  test('equal layouts distribute surplus evenly', () {
    for (final kind in [
      SurfaceLayoutKind.dualEqual,
      SurfaceLayoutKind.tripleEqual,
    ]) {
      final layout = SurfaceLayoutDefinition.forKind(kind);
      expect(layout.columns.map((column) => column.weight).toSet(), {1});
    }
  });

  test('weighted and four-Panel layouts preserve 2:3:2 columns', () {
    final triple = SurfaceLayoutDefinition.forKind(
      SurfaceLayoutKind.tripleTwoThreeTwo,
    );
    final four = SurfaceLayoutDefinition.forKind(
      SurfaceLayoutKind.fourCenterSubpanel,
    );
    for (final layout in [triple, four]) {
      expect(layout.columns.map((column) => column.minCol), [2, 3, 2]);
      expect(layout.columns.map((column) => column.weight), [2, 3, 2]);
    }
    expect(four.columns[1].slots.map((slot) => slot.key), [
      'center',
      'subpanel',
    ]);
    expect(four.columns[1].slots.map((slot) => slot.flex), [1, 1]);
  });
}
