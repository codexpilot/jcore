/// Message catalog lookup and localization support.
library;

/// An immutable message pack for a specific locale.
final class MessagePack {
  const MessagePack({
    required this.locale,
    required this.messages,
  });

  /// Normalized locale tag (e.g., 'fr', 'zh-Hant', 'fr-CA').
  final String locale;

  /// Message key to translated text map.
  final Map<String, String> messages;

  /// Parse and validate a message pack from JSON.
  ///
  /// Throws [FormatException] for malformed envelopes, empty keys or non-string values.
  factory MessagePack.fromJson(Map<String, dynamic> json) {
    final locale = json['locale'];
    if (locale is! String || locale.trim().isEmpty) {
      throw const FormatException('locale: Expected non-empty string');
    }

    final messages = json['messages'];
    if (messages is! Map<String, dynamic>) {
      throw const FormatException('messages: Expected object');
    }

    final validatedMessages = <String, String>{};
    for (final entry in messages.entries) {
      final key = entry.key;
      if (key.trim().isEmpty) {
        throw const FormatException('messages: Empty key not allowed');
      }

      final value = entry.value;
      if (value is! String) {
        throw FormatException('messages["$key"]: Expected string value');
      }

      validatedMessages[key] = value;
    }

    return MessagePack(
      locale: normalizeLocale(locale),
      messages: Map.unmodifiable(validatedMessages),
    );
  }
}

/// Result of a message catalog lookup.
final class MessageLookupResult {
  const MessageLookupResult({
    required this.message,
    required this.winningKey,
    required this.locale,
    required this.source,
    required this.placeholders,
  });

  /// The selected message text.
  final String message;

  /// The key that won the lookup (for diagnostics).
  final String winningKey;

  /// The locale that provided the message.
  final String locale;

  /// Whether the message came from 'runtime' or 'bundled' pack.
  final String source;

  /// Extracted placeholder names from the message.
  final Set<String> placeholders;

  /// Validate that expected arguments match the message placeholders.
  ///
  /// Throws [FormatException] if arguments don't match placeholders.
  void validateArguments(Set<String> expectedArgs) {
    final missing = expectedArgs.difference(placeholders);
    final unexpected = placeholders.difference(expectedArgs);

    if (missing.isNotEmpty || unexpected.isNotEmpty) {
      final errors = <String>[];
      if (missing.isNotEmpty) {
        errors.add('Missing placeholders: ${missing.join(', ')}');
      }
      if (unexpected.isNotEmpty) {
        errors.add('Unexpected placeholders: ${unexpected.join(', ')}');
      }
      throw FormatException('$winningKey: ${errors.join('; ')}');
    }
  }
}

/// Lookup a message from the catalog.
///
/// Implements the catalog contract fallback chain:
/// 1. Try each locale in fallback chain (exact → language+script → language)
/// 2. Within each locale, try bases in order
/// 3. Within each base, try runtime packs then bundled packs
///
/// Returns `null` if no message found in any pack.
/// Invalid placeholder arguments skip that candidate and continue fallback.
MessageLookupResult? lookupMessage({
  required String localeTag,
  required List<MessagePack> runtimePacks,
  required List<MessagePack> bundledPacks,
  required List<String> bases,
  String? suffix,
  Set<String>? expectedArgs,
}) {
  final localeChain = buildLocaleChain(localeTag);

  for (final locale in localeChain) {
    for (final base in bases) {
      // Try with suffix first, then without
      final keysToTry = suffix != null && suffix.isNotEmpty
          ? ['$base.$suffix', base]
          : [base];

      for (final key in keysToTry) {
        // Try runtime packs first
        final runtimeResult = _tryPacksForKey(
          key,
          locale,
          runtimePacks,
          'runtime',
          expectedArgs,
        );
        if (runtimeResult != null) return runtimeResult;

        // Then try bundled packs
        final bundledResult = _tryPacksForKey(
          key,
          locale,
          bundledPacks,
          'bundled',
          expectedArgs,
        );
        if (bundledResult != null) return bundledResult;
      }
    }
  }

  return null;
}

/// Try to find a message in the given packs for the specified key and locale.
MessageLookupResult? _tryPacksForKey(
  String key,
  String locale,
  List<MessagePack> packs,
  String source,
  Set<String>? expectedArgs,
) {
  for (final pack in packs) {
    if (pack.locale != locale) continue;
    
    final message = pack.messages[key];
    if (message == null) continue;

    final placeholders = extractPlaceholders(message);

    // If expectedArgs provided, validate placeholders
    if (expectedArgs != null) {
      final missing = expectedArgs.difference(placeholders);
      final unexpected = placeholders.difference(expectedArgs);

      // Invalid arguments - skip this candidate and continue fallback
      if (missing.isNotEmpty || unexpected.isNotEmpty) {
        continue;
      }
    }

    return MessageLookupResult(
      message: message,
      winningKey: key,
      locale: locale,
      source: source,
      placeholders: placeholders,
    );
  }

  return null;
}

/// Normalize a locale tag for consistent lookup.
///
/// Converts to canonical form: language[-Script][-Region]
/// Examples: `fr`, `zh-Hant`, `fr-CA`, `zh-Hant-TW`
String normalizeLocale(String tag) {
  final normalized = tag.trim().toLowerCase().replaceAll('_', '-');
  if (normalized.isEmpty) return 'en';

  final parts = normalized.split('-');
  final language = parts[0];

  String? script;
  String? region;

  for (var i = 1; i < parts.length; i++) {
    final part = parts[i];
    // Script: 4 letters (e.g., Hant, Latn)
    if (part.length == 4 && RegExp(r'^[a-z]+$').hasMatch(part)) {
      script = part[0].toUpperCase() + part.substring(1);
    }
    // Region: 2 letters or 3 digits (e.g., CA, 419)
    else if (part.length == 2 && RegExp(r'^[a-z]+$').hasMatch(part)) {
      region = part.toUpperCase();
    } else if (part.length == 3 && RegExp(r'^\d+$').hasMatch(part)) {
      region = part;
    }
  }

  final buffer = StringBuffer(language);
  if (script != null) buffer.write('-$script');
  if (region != null) buffer.write('-$region');

  return buffer.toString();
}

/// Build locale fallback chain: exact → language+script → language.
///
/// Examples:
/// - `fr-CA` → `['fr-CA', 'fr']`
/// - `zh-Hant-TW` → `['zh-Hant-TW', 'zh-Hant', 'zh']`
/// - `fr` → `['fr']`
///
/// Duplicates are removed.
List<String> buildLocaleChain(String tag) {
  final normalized = normalizeLocale(tag);
  final parts = normalized.split('-');

  final chain = <String>[];
  final seen = <String>{};

  // Try exact match
  if (seen.add(normalized)) {
    chain.add(normalized);
  }

  // Try language + script (if present and not already added)
  if (parts.length >= 2 && parts[1].length == 4) {
    final languageScript = '${parts[0]}-${parts[1]}';
    if (seen.add(languageScript)) {
      chain.add(languageScript);
    }
  }

  // Try language only
  if (seen.add(parts[0])) {
    chain.add(parts[0]);
  }

  return chain;
}

/// Extract placeholder names from a message template.
///
/// Finds patterns like `{name}`, `{first}`, `{count}`.
/// Returns set of unique placeholder names.
Set<String> extractPlaceholders(String message) {
  final placeholders = <String>{};
  final pattern = RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*)\}');

  for (final match in pattern.allMatches(message)) {
    placeholders.add(match.group(1)!);
  }

  return placeholders;
}
