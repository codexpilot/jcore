import 'dart:typed_data';

import 'numeric.dart';

/// Copies editable collections so a draft cannot mutate its baseline.
Object? copyEditedValue(Object? value) {
  if (value is Uint8List) return Uint8List.fromList(value);
  if (value is List<int>) return List<int>.of(value);
  if (value is List<double>) return List<double>.of(value);
  if (value is List<num>) return List<num>.of(value);
  if (value is List<bool>) return List<bool>.of(value);
  if (value is List<String>) return List<String>.of(value);
  if (value is List<BigInt>) return List<BigInt>.of(value);
  if (value is List<Numeric>) return List<Numeric>.of(value);
  if (value is List<DateTime>) return List<DateTime>.of(value);
  if (value is List) return value.map(copyEditedValue).toList();
  if (value is Map<String, dynamic>) {
    return {
      for (final entry in value.entries)
        entry.key: copyEditedValue(entry.value),
    };
  }
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key: copyEditedValue(entry.value),
    };
  }
  return value;
}

/// Detaches and protects a record baseline at every collection level.
Object? freezeEditedValue(Object? value) {
  if (value is Uint8List) return Uint8List.fromList(value).asUnmodifiableView();
  if (value is List<int>) return List<int>.unmodifiable(value);
  if (value is List<double>) return List<double>.unmodifiable(value);
  if (value is List<num>) return List<num>.unmodifiable(value);
  if (value is List<bool>) return List<bool>.unmodifiable(value);
  if (value is List<String>) return List<String>.unmodifiable(value);
  if (value is List<BigInt>) return List<BigInt>.unmodifiable(value);
  if (value is List<Numeric>) return List<Numeric>.unmodifiable(value);
  if (value is List<DateTime>) return List<DateTime>.unmodifiable(value);
  if (value is List) return List.unmodifiable(value.map(freezeEditedValue));
  if (value is Map<String, dynamic>) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries)
        entry.key: freezeEditedValue(entry.value),
    });
  }
  if (value is Map) {
    return Map.unmodifiable({
      for (final entry in value.entries)
        entry.key: freezeEditedValue(entry.value),
    });
  }
  return value;
}

/// Compares exact scalar values and the contents of JSON collections.
bool editedValuesEqual(Object? left, Object? right) {
  if (left is Numeric && right is Numeric) {
    return left.scale == right.scale && left.scaledValue == right.scaledValue;
  }
  if ((left is Uint8List) != (right is Uint8List)) return false;
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!editedValuesEqual(left[index], right[index])) return false;
    }
    return true;
  }
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final key in left.keys) {
      if (!right.containsKey(key) ||
          !editedValuesEqual(left[key], right[key])) {
        return false;
      }
    }
    return true;
  }
  return left == right;
}
