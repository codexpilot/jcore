// Native AOT benchmark. Input generation, parity checks and file I/O are untimed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:jcore/data.dart';
import 'package:jcore/src/model/data_model.dart' show decodeQueryBytes;
import 'package:jcore/src/processing/portable.dart' as portable;

import 'fixture.dart';

Object? keep;
typedef Run = Object Function();

Uint8List invoices(int n) {
  final rows = List.generate(
    n,
    (i) =>
        '{"n":"Invoice $i","i":${9007199254740993 + i},"amount":12345678901234567890.123400}',
  ).join(',');
  return utf8.encode(
    '{"data":[[$rows]],"meta":[['
    '{"i":10,"c":"invoice","n":"Invoice","t":300000,"p":0,"dt":0},'
    '{"i":11,"c":"i","n":"ID","t":400000,"p":10,"dt":3},'
    '{"i":12,"c":"amount","n":"Amount","t":400000,"p":10,"dt":20000},'
    '{"i":13,"c":"n","n":"Name","t":400000,"p":10,"dt":10000}'
    ']],"result":{"message":"successfull"}}',
  );
}

void check(DataModel a, DataModel b) {
  if (a.meta.length != b.meta.length || a.data.length != b.data.length) {
    throw StateError('Shape mismatch');
  }
  for (final (i, f) in a.meta.indexed) {
    final g = b.meta[i];
    if ((f.i, f.c, f.n, f.t, f.p, f.dt) != (g.i, g.c, g.n, g.t, g.p, g.dt)) {
      throw StateError('Metadata mismatch');
    }
  }
  for (final (r, row) in a.data.indexed) {
    for (final (c, value) in row.indexed) {
      final other = b.data[r][c];
      if (value.runtimeType != other.runtimeType ||
          value != other ||
          (value is Numeric &&
              other is Numeric &&
              value.scale != other.scale)) {
        throw StateError('Value mismatch at ($r, $c)');
      }
    }
  }
}

void measure(String name, Uint8List bytes) {
  DataModel current() => portable.decode(bytes, true).models.single;
  DataModel native() => decodeQueryBytes(bytes);
  final sample = current();
  check(sample, native());
  final n = sample.data.length;
  final runs = <String, Run>{'dart': current, 'native': native};
  if (name == 'tablex') {
    runs['dart+keys'] = () => current().rowsByCode;
    runs['native+keys'] = () => native().rowsByCode;
  }
  final reps = n <= 100
      ? 151
      : n <= 1000
      ? 61
      : 31;
  final times = {for (final key in runs.keys) key: <double>[]};
  final timer = Stopwatch();
  final cases = runs.entries.toList();
  for (int i = 0; i < reps + 8; i++) {
    for (int offset = 0; offset < cases.length; offset++) {
      final run = cases[(i + offset) % cases.length];
      timer.reset();
      timer.start();
      keep = run.value();
      timer.stop();
      if (i >= 8) {
        times[run.key]!.add(timer.elapsedTicks * 1000 / timer.frequency);
      }
    }
  }
  times.forEach((label, values) {
    values.sort();
    String p(double q) =>
        values[(q * values.length).ceil() - 1].toStringAsFixed(4);
    print('$name,$n,${bytes.length},$label,$reps,${p(.5)},${p(.95)}');
  });
}

void main(List<String> args) {
  print('payload,rows,bytes,method,samples,median_ms,p95_ms');
  if (args.isEmpty) {
    for (final n in [20, 100, 1000, 5000]) {
      measure('tablex', tablex(n));
    }
  }
  for (final path in args) {
    measure('tablex', File(path).readAsBytesSync());
  }
  for (final n in [100, 1000]) {
    measure('invoice', invoices(n));
  }
  if (keep == null) {
    throw StateError('No result');
  }
}
