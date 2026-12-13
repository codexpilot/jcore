import 'package:jcore/data.dart' show Numeric;

import 'metax_models.dart';

enum DomainSelectorMode { framework, template, solution, templateAndSolution }

/// Channels can be selected independently. Other entries must belong to the
/// selected channel, when one is supplied.
bool matchesMetaXDomain(
  DomainXEntry entry,
  DomainSelectorMode mode,
  int? channelId,
) {
  if (entry.active != 1) return false;
  if (mode != DomainSelectorMode.framework &&
      channelId != null &&
      entry.parent != channelId) {
    return false;
  }
  return switch (mode) {
    DomainSelectorMode.template => entry.id <= -1001,
    DomainSelectorMode.solution => entry.id >= 1,
    DomainSelectorMode.templateAndSolution =>
      entry.id <= -1001 || entry.id >= 1,
    DomainSelectorMode.framework => entry.id >= -1000 && entry.id <= -1,
  };
}

/// Convert editable text to the scalar used in a RecordX draft.
/// A cleared number is an explicit null. Text retains its whitespace.
Object? parseMetaXInput(String control, String text) {
  if (control == 'text') return text;
  final value = text.trim();
  switch (control) {
    case 'int64':
      if (value.isEmpty) return null;
      final parsed = BigInt.parse(value, radix: 10);
      if (parsed.toSigned(64) != parsed) {
        throw const FormatException('Enter a signed 64-bit integer.');
      }
      return parsed;
    case 'numeric':
      return value.isEmpty ? null : Numeric.parse(value);
    case 'number':
      return value.isEmpty ? null : int.parse(value, radix: 10);
    default:
      throw FormatException('Unsupported text control $control.');
  }
}
