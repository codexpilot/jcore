// The build hook bundles this library for the selected target. Each call
// borrows its input and returns a new owned buffer. No native view escapes.
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import '../data/numeric.dart';
import '../model/data_model.dart';
import '../model/metadata.dart';
import 'portable.dart' as portable;

const usesRust = true;

@Native<Uint8 Function()>(symbol: 'jcore_rust_only_v1')
external int _rustOnly();

final bool rustOnly = _rustOnly() == 1;

// A limit is a reported error in a Rust-only application. Never retry
// rejected data, missing symbols or a failed native operation in Dart.
T _fallback<T>(String reason, T Function() portableOperation) {
  if (rustOnly) {
    throw FormatException('JCore Rust-only processing: $reason');
  }
  return portableOperation();
}

const _maxBytes = 16 * 1024 * 1024;

// Converting unpaired UTF-16 code units to UTF-8 would replace user input.
final _unpaired = RegExp(r'[\uD800-\uDFFF]', unicode: true);

final class _Buffer extends Struct {
  external Pointer<Uint8> data;
  @UintPtr()
  external int len;
}

@Native<_Buffer Function(UintPtr)>(symbol: 'jcore_alloc')
external _Buffer _alloc(int len);
@Native<Void Function(_Buffer)>(symbol: 'jcore_free')
external void _free(_Buffer buffer);
@Native<_Buffer Function(Pointer<Uint8>, UintPtr)>(symbol: 'jcore_decode')
external _Buffer _decode(Pointer<Uint8> input, int length);
@Native<_Buffer Function(Pointer<Uint8>, UintPtr)>(symbol: 'jcore_json')
external _Buffer _json(Pointer<Uint8> input, int length);

T _call<T>(
  int length,
  void Function(Uint8List) fill,
  _Buffer Function(Pointer<Uint8>, int) execute,
  T Function(Uint8List) read,
) {
  final input = _alloc(length);
  if (input.data == nullptr) {
    throw const FormatException('Invalid native input length');
  }
  try {
    fill(input.data.asTypedList(length));
    final output = execute(input.data, input.len);
    if (output.data == nullptr) {
      throw const FormatException('Invalid native input');
    }
    try {
      return read(output.data.asTypedList(output.len));
    } finally {
      _free(output);
    }
  } finally {
    _free(input);
  }
}

ComposedQueryResult decode(Object body, bool attachPagination) => _read(
  body,
  _decode,
  0x3150584a, // JXP1
  (reader) => reader.groups(attachPagination),
  () => portable.decode(body, attachPagination),
);

dynamic decodeJson(Object body) => _read<dynamic>(
  body,
  _json,
  0x314a584a, // JXJ1
  (reader) => reader.cell(),
  () => portable.decodeJson(body),
);

T _read<T>(
  Object body,
  _Buffer Function(Pointer<Uint8>, int) execute,
  int signature,
  T Function(_Reader) parse,
  T Function() fallback,
) {
  if (body is String && body.length > _maxBytes) {
    return _fallback('input exceeds 16 MiB', fallback);
  }
  if (body is String && _unpaired.hasMatch(body)) {
    return _fallback('unpaired UTF-16 surrogate', fallback);
  }
  final bytes = body is String ? utf8.encode(body) : body as List<int>;
  if (bytes.length > _maxBytes) {
    return _fallback('input exceeds 16 MiB', fallback);
  }
  return _call(bytes.length, (input) => input.setAll(0, bytes), execute, (
    output,
  ) {
    final reader = _Reader(output);
    final tag = reader.u32();
    if (tag == 0x3144584a) {
      // JXD1
      return _fallback('nesting exceeds 64 levels', fallback);
    }
    if (tag == 0x3145584a) throw FormatException(reader.text()); // JXE1
    if (tag != signature) {
      throw StateError('Incompatible JCore native library.');
    }
    final result = parse(reader);
    if (reader.pos != output.length) {
      throw const FormatException('Unexpected trailing output');
    }
    return result;
  });
}

@Native<_Buffer Function(Pointer<Uint8>, UintPtr)>(symbol: 'jcore_collection')
external _Buffer _collection(Pointer<Uint8> input, int length);

@Native<_Buffer Function(Pointer<Uint8>, UintPtr)>(symbol: 'jcore_encode')
external _Buffer _encode(Pointer<Uint8> input, int length);

final class _UnsupportedInput implements Exception {
  const _UnsupportedInput(this.reason);
  final String reason;
}

final class _Writer {
  Uint8List bytes = Uint8List(256);
  late ByteData view = ByteData.sublistView(bytes);
  int length = 0;

  void reserve(int n) {
    final end = length + n;
    if (end <= bytes.length) return;
    if (end > _maxBytes) throw const _UnsupportedInput('buffer exceeds 16 MiB');
    final capacity = (bytes.length * 2).clamp(end, _maxBytes);
    bytes = Uint8List(capacity)..setRange(0, length, bytes);
    view = ByteData.sublistView(bytes);
  }

  void byte(int value) {
    reserve(1);
    bytes[length++] = value;
  }

  void u32(int value) {
    reserve(4);
    view.setUint32(length, value, Endian.little);
    length += 4;
  }

  void i64(int value) {
    reserve(8);
    view.setInt64(length, value, Endian.little);
    length += 8;
  }

  void text(String value) {
    if (value.length > _maxBytes - length) {
      throw const _UnsupportedInput('buffer exceeds 16 MiB');
    }
    if (_unpaired.hasMatch(value)) {
      throw const _UnsupportedInput('unpaired UTF-16 surrogate');
    }
    final encoded = utf8.encode(value);
    u32(encoded.length);
    reserve(encoded.length);
    bytes.setAll(length, encoded);
    length += encoded.length;
  }

  // Extended keys keep the original digits and scale. They are only used
  // when a whole batch cannot be represented by the compact i64 format.
  void key(Object? value) {
    if (value == null) {
      byte(0);
      return;
    }
    byte(switch (value) {
      int() => 1,
      BigInt() => 2,
      Numeric() => 3,
      double() when value.isFinite => 4,
      double() => throw const _UnsupportedInput('non-finite sort key'),
      _ => 5,
    });
    text(value.toString().toLowerCase());
  }

  void fill(Uint8List destination) => destination.setRange(0, length, bytes);

  void json(Object? value, [int depth = 0]) {
    if (depth > 64) throw const _UnsupportedInput('nesting exceeds 64 levels');
    switch (value) {
      case null:
        byte(0);
      case int():
        byte(1);
        i64(value);
      case String():
        byte(3);
        text(value);
      case bool():
        byte(value ? 5 : 4);
      case List():
        byte(6);
        u32(value.length);
        for (final item in value) {
          json(item, depth + 1);
        }
      case Map():
        byte(7);
        u32(value.length);
        for (final entry in value.entries) {
          final key = entry.key;
          if (key is! String) {
            throw const _UnsupportedInput('a JSON object key must be a string');
          }
          text(key);
          json(entry.value, depth + 1);
        }
      case BigInt() || Numeric() || double():
        if (value is double && !value.isFinite) {
          throw const _UnsupportedInput('non-finite number');
        }
        byte(8);
        text(value.toString());
      default:
        throw const _UnsupportedInput('unsupported JSON value');
    }
  }
}

String encode(Object? value) {
  try {
    final writer = _Writer()..json(value);
    return _call(writer.length, writer.fill, _encode, utf8.decode);
  } on _UnsupportedInput catch (error) {
    return _fallback(error.reason, () => portable.encode(value));
  }
}

final class _WideKey implements Exception {
  const _WideKey();
}

int _signed(Object? value) => switch (value) {
  int() => value,
  BigInt() when value.isValidInt => value.toInt(),
  _ => throw const _WideKey(),
};

// Keep Dart's case folding on both platforms. Rust filters only the exposed
// fields, sorts comparable keys, then returns indices into the original rows.
List<Map<String, dynamic>> collection(
  List<Map<String, dynamic>> source,
  List<String> fields,
  String needle,
  String? sort,
  bool descending,
) {
  if (fields.isEmpty && needle.isNotEmpty) return [];
  _Writer pack({required bool wide}) {
    final writer = _Writer()
      ..byte(sort == null ? 0 : (wide ? 3 : 1))
      ..byte(descending ? 1 : 0)
      ..u32(source.length)
      ..u32(needle.isEmpty ? 0 : fields.length)
      ..text(needle);
    Type? sortType, idType;
    int? scale;
    for (final row in source) {
      if (needle.isNotEmpty) {
        for (final field in fields) {
          writer.text(row[field]?.toString().toLowerCase() ?? '');
        }
      }
      if (sort == null) continue;
      if (wide) {
        writer.key(row['i']);
        writer.key(row[sort]);
        continue;
      }
      final id = row['i'];
      idType ??= id.runtimeType;
      if (idType != id.runtimeType) throw const _WideKey();
      writer.i64(_signed(id));
      final value = row[sort];
      writer.byte(value == null ? 0 : 1);
      if (value == null) continue;
      sortType ??= value.runtimeType;
      if (sortType != value.runtimeType) throw const _WideKey();
      if (value is String) {
        writer.bytes[0] = 2;
        writer.text(value.toLowerCase());
      } else if (value is Numeric) {
        scale ??= value.scale;
        if (value.scale != scale) throw const _WideKey();
        writer.i64(_signed(value.scaledValue));
      } else {
        writer.i64(_signed(value));
      }
    }
    return writer;
  }

  try {
    late final _Writer writer;
    try {
      writer = pack(wide: false);
    } on _WideKey {
      if (!rustOnly) {
        return portable.collection(source, fields, needle, sort, descending);
      }
      writer = pack(wide: true);
    }
    return _call(writer.length, writer.fill, _collection, (output) {
      final reader = _Reader(output);
      return List.generate(
        output.length ~/ 4,
        (_) => source[reader.u32()],
        growable: false,
      );
    });
  } on _UnsupportedInput catch (error) {
    return _fallback(
      error.reason,
      () => portable.collection(source, fields, needle, sort, descending),
    );
  }
}

final class _Reader {
  _Reader(this.bytes) : view = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData view;
  int pos = 0;
  int byte() => bytes[pos++];
  int u32() {
    final n = view.getUint32(pos, Endian.little);
    pos += 4;
    return n;
  }

  int i64() {
    final n = view.getInt64(pos, Endian.little);
    pos += 8;
    return n;
  }

  String text() {
    final n = u32();
    final start = pos;
    pos += n;
    // utf8.decode removes a leading BOM. Within a JSON string it is data.
    final value = utf8.decode(Uint8List.sublistView(bytes, start, pos));
    if (n >= 3 &&
        bytes[start] == 0xef &&
        bytes[start + 1] == 0xbb &&
        bytes[start + 2] == 0xbf) {
      return '\ufeff$value';
    }
    return value;
  }

  ComposedQueryResult groups(bool attachPagination) {
    final page = byte() == 0 ? null : _pagination();
    final size = u32();
    final models = <DataModel>[];
    for (var i = 0; i < size; i++) {
      final meta = List.generate(
        u32(),
        (_) => Metadata(
          i: i64(),
          c: text(),
          n: text(),
          t: u32(),
          p: i64(),
          dt: u32(),
        ),
        growable: false,
      );
      final rows = List.generate(
        u32(),
        (_) => List<dynamic>.generate(
          meta.isEmpty ? u32() : meta.length - 1,
          (_) => cell(),
          growable: false,
        ),
        growable: false,
      );
      models.add(
        DataModel(
          data: rows,
          meta: meta,
          pagination: attachPagination && i == 0 ? page : null,
        ),
      );
    }
    return (models: List<DataModel>.unmodifiable(models), pagination: page);
  }

  Pagination _pagination() {
    final limit = i64(), offset = i64(), total = i64(), more = byte();
    return Pagination(
      limit: limit,
      offset: offset,
      total: total < 0 ? null : total,
      hasMore: more == 0 ? null : more == 2,
    );
  }

  static final _limit = BigInt.one << 63;
  static final _safe = (BigInt.one << 53) - BigInt.one;
  Object? cell() {
    switch (byte()) {
      case 0:
        return null;
      case 1:
        return i64();
      case 2:
        return BigInt.from(i64());
      case 3:
        return text();
      case 4:
        return false;
      case 5:
        return true;
      case 6:
        return List<dynamic>.generate(u32(), (_) => cell());
      case 7:
        final count = u32();
        final map = <String, dynamic>{};
        for (var n = 0; n < count; n++) {
          final key = text();
          map[key] = cell();
        }
        return map;
      case 8:
        return Numeric.parse(text());
      case 9:
        final number = Numeric.parse(text());
        if (!number.isInteger) throw const FormatException('Fractional INT64');
        final n = number.toBigInt();
        if (n < -_limit || n >= _limit) {
          throw const FormatException('INT64 overflow');
        }
        return n;
      case 10:
        final n = BigInt.parse(text());
        return n.abs() <= _safe ? n.toInt() : n;
      case 11:
        return num.parse(text());
      default:
        throw const FormatException('Unknown value tag');
    }
  }
}
