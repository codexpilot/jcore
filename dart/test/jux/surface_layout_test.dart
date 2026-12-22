import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  test('catalog defines immutable, generic Panel arrangements', () {
    final catalog = SurfaceLayoutDefinition.standard;
    expect(catalog.map((layout) => layout.kind), SurfaceLayoutKind.values);
    expect(catalog.map((layout) => layout.slotKeys.length), [
      1,
      2,
      2,
      3,
      3,
      3,
      3,
      3,
      3,
      4,
      4,
    ]);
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
    expect(layout.columns.map((column) => column.minCol), [3, 2]);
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

  test('weighted triples move the major column from left to right', () {
    for (final (kind, shares) in const [
      (SurfaceLayoutKind.tripleThreeTwoTwo, [3, 2, 2]),
      (SurfaceLayoutKind.tripleTwoThreeTwo, [2, 3, 2]),
      (SurfaceLayoutKind.tripleTwoTwoThree, [2, 2, 3]),
    ]) {
      final triple = SurfaceLayoutDefinition.forKind(kind);
      expect(triple.slotKeys, ['left', 'center', 'right']);
      expect(triple.columns.map((column) => column.minCol), shares);
      expect(triple.columns.map((column) => column.weight), shares);
    }
  });

  test('comparison layouts use equal rows and two columns', () {
    for (final (kind, shares, leftSlots) in const [
      (SurfaceLayoutKind.tripleThreeTwoStack, [3, 2], ['left']),
      (SurfaceLayoutKind.tripleTwoThreeStack, [2, 3], ['left']),
      (SurfaceLayoutKind.fourEqualGrid, [2, 2], ['leftTop', 'leftBottom']),
    ]) {
      final layout = SurfaceLayoutDefinition.forKind(kind);
      expect(layout.fixedEqualRows, isTrue);
      expect(layout.columns.map((c) => c.minCol), shares);
      expect(layout.columns.map((c) => c.weight), shares);
      expect(layout.slotKeys, [...leftSlots, 'rightTop', 'rightBottom']);
    }
  });

  test('four-Panel layout keeps its 2:3:2 center stack', () {
    final four = SurfaceLayoutDefinition.forKind(
      SurfaceLayoutKind.fourCenterSubpanel,
    );
    expect(four.columns.map((column) => column.minCol), [2, 3, 2]);
    expect(four.fixedEqualRows, isFalse);
    expect(four.columns.map((column) => column.weight), [2, 3, 2]);
    expect(four.columns[1].slots.map((slot) => slot.key), [
      'center',
      'subpanel',
    ]);
    expect(four.columns[1].slots.map((slot) => slot.flex), [1, 1]);
  });
}
