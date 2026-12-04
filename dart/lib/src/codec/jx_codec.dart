/// Encoding and decoding utilities for JX data transport.
library;

import 'package:jcore/models.dart';

import '../data/numeric.dart';

/// Encodes and decodes data for JX query transport.
class JxCodec {
  /// Encode a request with operation parameters and data.
  static Map<String, dynamic> encodeRequest(
    Map<String, dynamic> op,
    dynamic data,
    List<ParamX> params,
  ) {
    return <String, dynamic>{
      if (op.isNotEmpty) 'op': buildOpArray(op, params),
      'data': encodeData(data),
    };
  }

  /// Build operation parameter array from key-value map.
  static List<Map<String, dynamic>> buildOpArray(
    Map<String, dynamic> op,
    List<ParamX> params,
  ) {
    return op.entries.map((e) => {e.key: encodeValue(e.value)}).toList();
  }

  /// Encode data recursively, handling Lists and Maps.
  static dynamic encodeData(dynamic data) => encodeValue(data);

  /// Encode individual value, handling BigInt and other types.
  static dynamic encodeValue(dynamic value) {
    if (value is BigInt) return value.toString();
    if (value is Numeric) {
      return value.scale == 0 ? value.toBigInt().toString() : value.toString();
    }
    if (value is List) {
      return value.map(encodeValue).toList();
    }
    if (value is Map) {
      return value.map((key, cell) => MapEntry(key, encodeValue(cell)));
    }
    return value;
  }

  /// Parse and validate a record version value.
  static int? recordVersion(Object? value) {
    if (value == null) return null;
    if (value is int && value >= 0) return value;
    throw FormatException('Invalid record version: $value.');
  }
}
