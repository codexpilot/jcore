@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:jcore/data.dart' show Numeric;
import 'package:jcore/src/processing/backend.dart' as engine;
import 'package:test/test.dart';

void main() {
  const root = '../contracts/queryx';
  final cases = (jsonDecode(
    File('$root/cases.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();

  test('the native suite covers every shared response exactly once', () {
    expect(engine.usesRust, isTrue);
    expect(cases, isNotEmpty);
    final files = Directory(root)
        .listSync()
        .map((file) => file.uri.pathSegments.last)
        .where((name) => name.endsWith('.json') && name != 'cases.json');
    expect(cases.map((entry) => entry['file']), unorderedEquals(files));
  });

  for (final entry in cases) {
    final file = entry['file'] as String;
    test('QueryX native response $file', () {
      // Keep the wire bytes intact, including trailing zeros and 64-bit IDs.
      final bytes = File('$root/$file').readAsBytesSync();
      if (entry['reject'] == true) {
        expect(() => engine.decode(bytes, true).models, throwsFormatException);
        return;
      }
      if (entry['error'] case final String message) {
        expect(
          () => engine.decode(bytes, true).models,
          throwsA(
            isA<FormatException>().having((e) => e.message, 'message', message),
          ),
        );
        return;
      }

      final models = engine.decode(bytes, true).models;
      final groups = (entry['groups'] as List).cast<Map<String, dynamic>>();
      expect(models, hasLength(groups.length));
      for (final (index, model) in models.indexed) {
        final group = groups[index];
        final fields = (group['fields'] as List).cast<String>();
        final rows = (group['rows'] as List).cast<List>();
        expect(model.meta.first.i, group['model']);
        expect(model.meta.skip(1).map((d) => d.c), fields);
        expect(model.data, hasLength(rows.length));
        for (final (r, row) in model.data.indexed) {
          expect(row, hasLength(fields.length));
          expect(rows[r], hasLength(fields.length));
          for (final (c, value) in row.indexed) {
            final token = rows[r][c] as String?;
            if (token == null) {
              expect(value, isNull);
            } else if (fields[c] == 'amount') {
              expect(value, isA<Numeric>());
              expect(value.toString(), token);
            } else {
              expect(value, BigInt.parse(token));
            }
          }
        }
      }
    });
  }
}
