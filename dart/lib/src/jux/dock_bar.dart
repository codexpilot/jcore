import '../data/numeric.dart';
import 'bar.dart';

/// Fixed thickness of the navigation dock in logical pixels.
///
/// [span] is the width of a side rail or the height of a bottom dock.
/// The workspace decides which placement is available.
final class DockBar extends Bar {
  DockBar({Numeric? span, super.alignment, super.anchor})
    : super(span: span ?? _defaultSpan);

  static final _defaultSpan = Numeric.from(50);

  factory DockBar.fromJson(Map<String, Object?> json) {
    final bar = Bar.fromJson(json);
    if (bar.minCol != 1) {
      throw const FormatException('minCol must be 1 for a dock');
    }
    if (bar.weight.scaledValue != BigInt.zero) {
      throw const FormatException('weight must be zero for a dock');
    }
    if (bar.behaviour != BarBehaviour.keep) {
      throw const FormatException('behaviour must be keep for a dock');
    }
    return DockBar(
      span: json['span'] == null ? null : bar.span,
      alignment: bar.alignment,
      anchor: bar.anchor,
    );
  }
}
