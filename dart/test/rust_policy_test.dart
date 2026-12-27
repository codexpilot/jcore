@TestOn('vm')
library;

import 'package:jcore/rust.dart';
import 'package:test/test.dart';

void main() {
  test('a standard library does not satisfy a Rust-only app', () {
    expect(
      requireRust,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'reason',
          contains('rust_only'),
        ),
      ),
    );
  });
}
