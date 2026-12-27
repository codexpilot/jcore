/// Entry point for native applications that require Rust in every isolate.
/// Importing this library requires a target with dart:ffi support.
library;

import 'src/processing/native.dart' as native;

/// Verify the native library and build policy before starting the application.
void requireRust() {
  if (!native.rustOnly) {
    throw StateError(
      'This application requires a Rust-only JCore library. '
      'Set hooks.user_defines.jcore.rust_only to true and rebuild.',
    );
  }
}
