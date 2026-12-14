import '../data/numeric.dart';
import 'bar.dart';
import 'dock_bar.dart';

/// Window-level rules, applied once before sizing the Surface.
final class WorkspaceBar extends Bar {
  WorkspaceBar({
    super.minCol,
    super.span,
    super.weight,
    super.behaviour,
    super.alignment,
    super.anchor,
    super.collapseOrder,
    this.minWidthForSideDock = _sideThreshold,
    DockBar? dock,
  }) : dock = dock ?? _defaultDock {
    if (!minWidthForSideDock.isFinite || minWidthForSideDock < 0) {
      throw ArgumentError.value(
        minWidthForSideDock,
        'minWidthForSideDock',
        'Must be finite and nonnegative',
      );
    }
  }

  static const double _sideThreshold = 375;
  static final _defaultDock = DockBar();
  static const double compactBreakpoint = 600;
  static const int compactMaxBars = 2;

  /// Exclusive lower bound in logical pixels, before dock or inset deductions.
  final double minWidthForSideDock;

  /// Navigation dock constraints, independent of the content span.
  final DockBar dock;

  bool allowsSideDock(double windowWidth) =>
      windowWidth.isFinite && windowWidth > minWidthForSideDock;

  /// Fit whole bars after deducting the effective dock and horizontal insets.
  /// A blocked side preference temporarily uses the full-width bottom layout.
  /// Zero means even one content unit would exceed the usable width.
  int capacityFor(
    double windowWidth, {
    bool sideDock = false,
    double horizontalInsets = 0,
  }) {
    if (!windowWidth.isFinite || windowWidth < 0) {
      throw ArgumentError.value(windowWidth, 'windowWidth');
    }
    if (!horizontalInsets.isFinite || horizontalInsets < 0) {
      throw ArgumentError.value(horizontalInsets, 'horizontalInsets');
    }
    var available = Numeric.from(windowWidth) - Numeric.from(horizontalInsets);
    if (sideDock && allowsSideDock(windowWidth)) available -= dock.span;
    if (available < span) return 0;

    // Divide at a common decimal scale so an exact fit never loses a unit.
    final ten = BigInt.from(10);
    final width = available.scaledValue * ten.pow(span.scale);
    final unit = span.scaledValue * ten.pow(available.scale);
    final count = (width ~/ unit).toInt();
    return windowWidth < compactBreakpoint && count > compactMaxBars
        ? compactMaxBars
        : count;
  }

  factory WorkspaceBar.fromJson(Map<String, Object?> json) {
    final bar = Bar.fromJson(json);
    final threshold = json['minWidthForSideDock'] ?? _sideThreshold;
    final dock = json['dock'];
    if (threshold is! num) {
      throw const FormatException('minWidthForSideDock must be a number');
    }
    if (dock != null && dock is! Map<String, Object?>) {
      throw const FormatException('dock must be an object');
    }
    DockBar? dockBar;
    if (dock is Map<String, Object?>) {
      try {
        dockBar = DockBar.fromJson(dock);
      } on FormatException catch (error) {
        throw FormatException('dock.${error.message}');
      }
    }
    try {
      return WorkspaceBar(
        minCol: bar.minCol,
        span: bar.span,
        weight: bar.weight,
        behaviour: bar.behaviour,
        alignment: bar.alignment,
        anchor: bar.anchor,
        collapseOrder: bar.collapseOrder,
        minWidthForSideDock: threshold.toDouble(),
        dock: dockBar,
      );
    } on ArgumentError catch (error) {
      throw FormatException('${error.name} ${error.message}');
    }
  }

  @override
  Map<String, Object> toJson() => {
    ...super.toJson(),
    'minWidthForSideDock': minWidthForSideDock,
    'dock': dock.toJson(),
  };
}
