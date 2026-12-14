import '../data/numeric.dart';

/// How a parent handles an item when its minimum no longer fits.
enum BarBehaviour {
  /// Retain the item in the current row.
  keep,

  /// Move the whole item to the next row.
  wrap,

  /// Release the space and keep the item available through another view.
  collapse,
}

/// Content alignment along one axis of the allocated space.
enum BarAlign { start, center, end, stretch }

typedef BarAlignment = ({BarAlign horizontal, BarAlign vertical});

/// Parent edges to follow on resize. Start and end follow reading direction.
enum BarAnchor { start, end, top, bottom }

/// A layout request shared by JUX definitions and field bindings.
///
/// Content uses a 160 dp unit by default. The parent resolves the actual
/// size after fitting the row and distributing surplus space.
abstract interface class IBar {
  static const int defaultSpan = 160;
  static const int panelMinimum = 2;

  /// Size of one unit in logical pixels.
  Numeric get span;

  /// Minimum number of whole units required while visible.
  int get minCol;

  /// Relative share of surplus space. Zero opts out of growth.
  Numeric get weight;

  BarBehaviour get behaviour;
  BarAlignment get alignment;

  /// An empty set leaves the item in normal flow.
  Set<BarAnchor> get anchor;

  /// Lower values collapse first. Only applies to [BarBehaviour.collapse].
  int? get collapseOrder;
}

/// Space required before the parent distributes any surplus.
extension BarDimensions on IBar {
  Numeric get minimumExtentDp => span * minCol;
}

/// Immutable, framework-independent implementation of [IBar].
base class Bar implements IBar {
  Bar({
    this.minCol = 1,
    Numeric? span,
    Numeric? weight,
    this.behaviour = BarBehaviour.keep,
    this.alignment = (horizontal: BarAlign.stretch, vertical: BarAlign.stretch),
    Set<BarAnchor> anchor = const {},
    this.collapseOrder,
  }) : span = span ?? _defaultSpan,
       weight = weight ?? Numeric.from(0),
       anchor = Set.unmodifiable(anchor) {
    if (minCol < 1) {
      throw ArgumentError.value(minCol, 'minCol', 'Must be positive');
    }
    if (this.span.scaledValue.sign <= 0) {
      throw ArgumentError.value(this.span, 'span', 'Must be positive');
    }
    if (this.weight.scaledValue.isNegative) {
      throw ArgumentError.value(this.weight, 'weight', 'Must be nonnegative');
    }
    if (collapseOrder != null &&
        (behaviour != BarBehaviour.collapse || collapseOrder! < 0)) {
      throw ArgumentError.value(
        collapseOrder,
        'collapseOrder',
        'Requires collapse behaviour and a nonnegative order',
      );
    }
  }

  static final _defaultSpan = Numeric.from(IBar.defaultSpan);

  @override
  final Numeric span;
  @override
  final int minCol;
  @override
  final Numeric weight;
  @override
  final BarBehaviour behaviour;
  @override
  final BarAlignment alignment;
  @override
  final Set<BarAnchor> anchor;
  @override
  final int? collapseOrder;

  /// Reads decimal strings or JSON numbers.
  factory Bar.fromJson(Map<String, Object?> json) {
    final alignment = json['alignment'] ?? const <String, Object?>{};
    if (alignment is! Map<String, Object?>) {
      throw const FormatException('alignment must be an object');
    }
    final edges = json['anchor'] ?? const [];
    if (edges is! List) throw const FormatException('anchor must be a list');
    final minCol = json['minCol'] ?? 1;
    final order = json['collapseOrder'];
    if (minCol is! int) {
      throw const FormatException('minCol must be an integer');
    }
    if (order != null && order is! int) {
      throw const FormatException('collapseOrder must be an integer');
    }
    try {
      return Bar(
        minCol: minCol,
        span: _decimal(json, 'span'),
        weight: _decimal(json, 'weight'),
        behaviour: _choice(
          BarBehaviour.values,
          json['behaviour'] ?? 'keep',
          'behaviour',
        ),
        alignment: (
          horizontal: _choice(
            BarAlign.values,
            alignment['horizontal'] ?? 'stretch',
            'alignment.horizontal',
          ),
          vertical: _choice(
            BarAlign.values,
            alignment['vertical'] ?? 'stretch',
            'alignment.vertical',
          ),
        ),
        anchor: {
          for (final edge in edges) _choice(BarAnchor.values, edge, 'anchor'),
        },
        collapseOrder: order as int?,
      );
    } on ArgumentError catch (error) {
      throw FormatException('${error.name} ${error.message}');
    }
  }

  /// Preserve exact decimal digits and scale through a JSON round trip.
  Map<String, Object> toJson() => {
    'span': span.toString(),
    'minCol': minCol,
    'weight': weight.toString(),
    'behaviour': behaviour.name,
    'alignment': {
      'horizontal': alignment.horizontal.name,
      'vertical': alignment.vertical.name,
    },
    'anchor': [
      for (final edge in BarAnchor.values)
        if (anchor.contains(edge)) edge.name,
    ],
    'collapseOrder': ?collapseOrder,
  };

  static Numeric? _decimal(Map<String, Object?> json, String key) {
    final raw = json[key];
    if (raw == null) return null;
    if (raw is num || raw is String) {
      final number = Numeric.tryParse(raw.toString());
      if (number != null) return number;
    }
    throw FormatException('$key must be a finite decimal');
  }

  static T _choice<T extends Enum>(List<T> values, Object? raw, String key) {
    for (final item in values) {
      if (item.name == raw) return item;
    }
    throw FormatException('Invalid $key: $raw');
  }
}
