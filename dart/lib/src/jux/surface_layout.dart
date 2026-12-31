/// Generic arrangements for Panel placements inside a Surface.
///
/// These definitions describe slots and sizing. They do not assign business
/// meanings to the Panels placed in those slots.
enum SurfaceLayoutKind {
  single,
  dualEqual,
  dualMajorMinor,
  tripleEqual,
  tripleThreeTwoTwo,
  tripleTwoThreeTwo,
  tripleTwoTwoThree,
  tripleThreeTwoStack,
  tripleTwoThreeStack,
  tripleStackTwoThree,
  tripleStackThreeTwo,
  fourCenterSubpanel,
  fourEqualGrid,
  tripleTopMajorMinor,
  tripleTopMinorMajor,
  tripleTopEqual,
}

/// One Panel location in a column. Multiple slots form a vertical stack.
///
/// [key] identifies geometry within a layout definition. It is not a UIX ID,
/// route segment or accessibility identifier for a bound Panel.
final class SurfaceLayoutSlot {
  const SurfaceLayoutSlot(this.key, {this.flex = 1});

  final String key;

  /// Initial share of the height available to this column's slots.
  final int flex;
}

/// A column below the spanning slot, or a full-height column without one.
final class SurfaceLayoutColumn {
  const SurfaceLayoutColumn({
    required this.key,
    required this.minCol,
    required this.weight,
    required this.slots,
  });

  /// Stable geometry key used to retain split preferences.
  ///
  /// Hosts supply semantic splitter identities separately from this key.
  final String key;

  /// Minimum width in JUX content units.
  final int minCol;

  /// Relative share of width beyond all column minimums.
  ///
  /// A zero weight keeps a column at its minimum while other columns grow.
  final int weight;

  /// One Panel fills the column. Multiple Panels stack from top to bottom.
  final List<SurfaceLayoutSlot> slots;
}

/// Immutable JCore description of a reusable Surface arrangement.
final class SurfaceLayoutDefinition {
  const SurfaceLayoutDefinition._(
    this.kind,
    this.columns, {
    this.fixedEqualRows = false,
    this.topSlot,
  });

  final SurfaceLayoutKind kind;
  final List<SurfaceLayoutColumn> columns;

  /// A full-width row above the columns. Any compatible Panel can occupy it.
  final SurfaceLayoutSlot? topSlot;

  /// Both columns follow the same minimum and always receive equal widths.
  bool get sharedColumnWidth =>
      kind == SurfaceLayoutKind.fourEqualGrid ||
      kind == SurfaceLayoutKind.tripleTopEqual;

  /// Stacked slots divide the column equally, without a movable divider.
  final bool fixedEqualRows;

  List<String> get slotKeys => List.unmodifiable([
    ?topSlot?.key,
    for (final column in columns)
      for (final slot in column.slots) slot.key,
  ]);

  /// Returns the shared built-in layout for [kind].
  static SurfaceLayoutDefinition forKind(SurfaceLayoutKind kind) =>
      _definitions[kind]!;

  /// All built-in layouts, in the order shown by TestApp.
  static List<SurfaceLayoutDefinition> get standard =>
      List.unmodifiable(_definitions.values);
}

// Match the minimum and surplus weight so each column keeps its share
// as the Surface grows. Only the position of the major column changes.
const _left2 = SurfaceLayoutColumn(
  key: 'left',
  minCol: 2,
  weight: 2,
  slots: [SurfaceLayoutSlot('left')],
);
const _left3 = SurfaceLayoutColumn(
  key: 'left',
  minCol: 3,
  weight: 3,
  slots: [SurfaceLayoutSlot('left')],
);
const _center2 = SurfaceLayoutColumn(
  key: 'center',
  minCol: 2,
  weight: 2,
  slots: [SurfaceLayoutSlot('center')],
);
const _center3 = SurfaceLayoutColumn(
  key: 'center',
  minCol: 3,
  weight: 3,
  slots: [SurfaceLayoutSlot('center')],
);
const _right2 = SurfaceLayoutColumn(
  key: 'right',
  minCol: 2,
  weight: 2,
  slots: [SurfaceLayoutSlot('right')],
);
const _right3 = SurfaceLayoutColumn(
  key: 'right',
  minCol: 3,
  weight: 3,
  slots: [SurfaceLayoutSlot('right')],
);
const _leftStack = [
  SurfaceLayoutSlot('leftTop'),
  SurfaceLayoutSlot('leftBottom'),
];
const _leftStack2 = SurfaceLayoutColumn(
  key: 'left',
  minCol: 2,
  weight: 2,
  slots: _leftStack,
);
const _rightStack = [
  SurfaceLayoutSlot('rightTop'),
  SurfaceLayoutSlot('rightBottom'),
];
const _rightStack2 = SurfaceLayoutColumn(
  key: 'right',
  minCol: 2,
  weight: 2,
  slots: _rightStack,
);

const _major = SurfaceLayoutColumn(
  key: 'major',
  minCol: 3,
  weight: 1,
  slots: [SurfaceLayoutSlot('major')],
);
const _minor = SurfaceLayoutColumn(
  key: 'minor',
  minCol: 2,
  weight: 0,
  slots: [SurfaceLayoutSlot('minor')],
);
const _equal = [
  SurfaceLayoutColumn(
    key: 'first',
    minCol: 2,
    weight: 1,
    slots: [SurfaceLayoutSlot('first')],
  ),
  SurfaceLayoutColumn(
    key: 'second',
    minCol: 2,
    weight: 1,
    slots: [SurfaceLayoutSlot('second')],
  ),
];
const _top = SurfaceLayoutSlot('top');

const _definitions = <SurfaceLayoutKind, SurfaceLayoutDefinition>{
  SurfaceLayoutKind.single: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.single,
    [
      SurfaceLayoutColumn(
        key: 'primary',
        minCol: 2,
        weight: 1,
        slots: [SurfaceLayoutSlot('primary')],
      ),
    ],
  ),
  SurfaceLayoutKind.dualEqual: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.dualEqual,
    _equal,
  ),
  SurfaceLayoutKind.dualMajorMinor: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.dualMajorMinor,
    [_major, _minor],
  ),
  SurfaceLayoutKind.tripleEqual: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleEqual,
    [
      SurfaceLayoutColumn(
        key: 'first',
        minCol: 2,
        weight: 1,
        slots: [SurfaceLayoutSlot('first')],
      ),
      SurfaceLayoutColumn(
        key: 'center',
        minCol: 2,
        weight: 1,
        slots: [SurfaceLayoutSlot('center')],
      ),
      SurfaceLayoutColumn(
        key: 'last',
        minCol: 2,
        weight: 1,
        slots: [SurfaceLayoutSlot('last')],
      ),
    ],
  ),
  SurfaceLayoutKind.tripleThreeTwoTwo: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleThreeTwoTwo,
    [_left3, _center2, _right2],
  ),
  SurfaceLayoutKind.tripleTwoThreeTwo: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleTwoThreeTwo,
    [_left2, _center3, _right2],
  ),
  SurfaceLayoutKind.tripleTwoTwoThree: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleTwoTwoThree,
    [_left2, _center2, _right3],
  ),
  SurfaceLayoutKind.tripleThreeTwoStack: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleThreeTwoStack,
    [_left3, _rightStack2],
    fixedEqualRows: true,
  ),
  SurfaceLayoutKind.tripleTwoThreeStack: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleTwoThreeStack,
    [
      _left2,
      SurfaceLayoutColumn(
        key: 'right',
        minCol: 3,
        weight: 3,
        slots: _rightStack,
      ),
    ],
    fixedEqualRows: true,
  ),
  SurfaceLayoutKind.tripleStackTwoThree: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleStackTwoThree,
    [_leftStack2, _right3],
    fixedEqualRows: true,
  ),
  SurfaceLayoutKind.tripleStackThreeTwo: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleStackThreeTwo,
    [
      SurfaceLayoutColumn(key: 'left', minCol: 3, weight: 3, slots: _leftStack),
      _right2,
    ],
    fixedEqualRows: true,
  ),
  SurfaceLayoutKind.fourCenterSubpanel: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.fourCenterSubpanel,
    [
      _left2,
      SurfaceLayoutColumn(
        key: 'centerColumn',
        minCol: 3,
        weight: 3,
        slots: [SurfaceLayoutSlot('center'), SurfaceLayoutSlot('subpanel')],
      ),
      _right2,
    ],
  ),
  SurfaceLayoutKind.fourEqualGrid: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.fourEqualGrid,
    [_leftStack2, _rightStack2],
    fixedEqualRows: true,
  ),
  SurfaceLayoutKind.tripleTopMajorMinor: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleTopMajorMinor,
    [_major, _minor],
    topSlot: _top,
  ),
  SurfaceLayoutKind.tripleTopMinorMajor: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleTopMinorMajor,
    [_minor, _major],
    topSlot: _top,
  ),
  SurfaceLayoutKind.tripleTopEqual: SurfaceLayoutDefinition._(
    SurfaceLayoutKind.tripleTopEqual,
    _equal,
    topSlot: _top,
  ),
};
