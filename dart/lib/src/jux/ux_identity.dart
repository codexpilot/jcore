/// Identity and text reference types for JUX semantics and localization.
///
/// Provides immutable types for:
/// - Target paths with URI-encoded segments for stable semantic identifiers
/// - Text references with ordered message bases and fallback for localization
library;

/// Immutable target path built from raw segments with proper URI encoding.
///
/// Each segment is URI-encoded including embedded periods as %2E.
/// Empty segments are rejected. Use [build] to construct safely.
final class UxTargetPath {
  const UxTargetPath._(this.segments, this.encoded);

  /// Raw unencoded segments.
  final List<String> segments;

  /// Complete encoded path with segments joined by periods.
  final String encoded;

  /// Build a target path from raw segments.
  ///
  /// Each segment is URI-encoded including embedded periods. Empty segments
  /// are rejected with [FormatException].
  factory UxTargetPath.build(List<String> rawSegments) {
    if (rawSegments.isEmpty) {
      throw FormatException('Target path requires at least one segment');
    }

    final encoded = <String>[];
    for (final segment in rawSegments) {
      if (segment.isEmpty) {
        throw FormatException('Target path segment cannot be empty');
      }
      // URI encode, then also escape embedded periods
      final uriEncoded = Uri.encodeComponent(segment);
      final periodEscaped = uriEncoded.replaceAll('.', '%2E');
      encoded.add(periodEscaped);
    }

    return UxTargetPath._(
      List.unmodifiable(rawSegments),
      encoded.join('.'),
    );
  }

  @override
  String toString() => encoded;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UxTargetPath && other.encoded == encoded;

  @override
  int get hashCode => encoded.hashCode;
}

/// Immutable text reference with ordered message bases and fallback.
///
/// Holds the lookup sequence for localized text:
/// - [bases]: Ordered message keys to try (most specific first)
/// - [fallback]: Original metadata text to use when no translation exists
///
/// Optional suffixes like `.hint`, `.tooltip`, or `.accessibleName` are
/// applied during lookup, not stored here.
final class UxTextReference {
  const UxTextReference({
    required this.bases,
    required this.fallback,
  });

  /// Ordered message keys to try during lookup (most specific first).
  ///
  /// For example, for a field `ttx` in panel `tablex_form` with
  /// schema `tablex`:
  /// - `panel.tablex_form.field.ttx`
  /// - `field.tablex.ttx`
  final List<String> bases;

  /// Original metadata text to use when no translation is found.
  ///
  /// For a field this is typically the `label`. Never null or empty.
  final String fallback;

  /// Create a text reference from a single base and fallback.
  factory UxTextReference.single(String base, String fallback) {
    return UxTextReference(bases: [base], fallback: fallback);
  }

  /// Create a text reference from multiple ordered bases and fallback.
  ///
  /// Bases are tried in order during lookup (most specific first).
  factory UxTextReference.multiple(List<String> bases, String fallback) {
    if (bases.isEmpty) {
      throw ArgumentError.value(bases, 'bases', 'Must provide at least one base');
    }
    return UxTextReference(bases: List.unmodifiable(bases), fallback: fallback);
  }

  @override
  String toString() => 'UxTextReference(bases: $bases, fallback: "$fallback")';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UxTextReference &&
          _listEquals(other.bases, bases) &&
          other.fallback == fallback;

  @override
  int get hashCode => Object.hash(Object.hashAll(bases), fallback);

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Validate an optional textKey override.
///
/// Returns the validated key or null if not provided.
/// Throws [FormatException] if the key is invalid:
/// - Must not be null when present
/// - Must not be empty or whitespace-only
/// - Must not have leading/trailing whitespace
/// - Must not contain empty dotted segments (e.g., "a..b" or ".a" or "a.")
String? validateTextKey(dynamic value, String path) {
  if (value == null) return null;

  if (value is! String) {
    throw FormatException('$path.textKey must be a string, got ${value.runtimeType}');
  }

  if (value.isEmpty) {
    throw FormatException('$path.textKey cannot be empty');
  }

  if (value != value.trim()) {
    throw FormatException('$path.textKey cannot have leading/trailing whitespace');
  }

  // Check for empty segments in dotted path
  final segments = value.split('.');
  if (segments.any((s) => s.isEmpty)) {
    throw FormatException('$path.textKey cannot contain empty segments: "$value"');
  }

  return value;
}
