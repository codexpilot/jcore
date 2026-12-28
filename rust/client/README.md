# JCore native processing

JCore exposes one Dart API. The [conditional export](../../dart/lib/src/processing/backend.dart) selects the [native adapter](../../dart/lib/src/processing/native.dart) on the Dart VM and the [Dart implementation](../../dart/lib/src/processing/portable.dart) on the web. The HTTP format, query IDs and Flutter imports stay the same.

See [Rust client and server boundaries](../../docs/architecture/rust-boundaries.md) for the client boundary, Serde review and dependency checks.

## Build

Use the full repository with `dart/` and `rust/client/` in the same checkout. Native developers and CI need [Rustup](https://rustup.rs/) and the target platform's build tools. The [Dart build hook](../../dart/hook/build.dart) uses [native_toolchain_rust](https://pub.dev/packages/native_toolchain_rust) with the pinned [toolchain](rust-toolchain.toml) and `Cargo.lock`. The first build downloads the Rust toolchain components and crates. Subsequent builds can reuse the local cache.

Run `flutter pub get` in each consuming app after updating the dependency, then rebuild it. Hot reload cannot add the initial native library. Web builds skip native compilation. Native builds report missing toolchain or library errors.

## Rust-only applications

ContextStudio and the AIX TestApp host opt into strict processing. Add the following to the application's root pubspec for a native-only JDX/JDB client.

```yaml
hooks:
  user_defines:
    jcore:
      rust_only: true
```

Import `package:jcore/rust.dart` and call `requireRust()` before `runApp`. That entry point requires FFI. The build hook enables the Cargo feature `rust-only`. The compiled library exposes the policy to every isolate, including code in shared dependencies. The startup check fails if the library is missing or was built with the default policy. The shared JSON helpers in `package:jcore/processing.dart` use this same policy.

## Processing contract

- **QueryX.** [The Rust reader](src/lib.rs) receives UTF-8 bytes directly from ApiGateway, validates the [response envelope](../../docs/architecture/query-response-contract.md), and projects each row into descriptor order. System rows without descriptors retain wire order. Dart constructs immutable DataModel snapshots and preserves the existing attached and detached pagination APIs.
- **Exact values.** INT64 cells use signed 64-bit lanes or exact integral exponent conversion. NUMERIC tokens retain decimal scale. In JSONB fields, integers outside the JavaScript safe range become BigInt and decimal or exponent tokens become Numeric. This also applies inside arrays and objects. Consumers serializing these values should use the gateway's exact encoder. Ordinary session, catalog and JUX option JSON retains ordinary Dart numbers.
- **Requests.** [The encoder](src/operations.rs) escapes keys and strings, validates numeric tokens and writes BigInt and Numeric as unquoted JSON numbers. Both platforms preserve map order.
- **Collections.** Dart normalizes case and selects the panel's declared fields. Rust filters the supplied values and sorts homogeneous strings, integers and fixed-scale decimal coefficients. It compares text by UTF-16 code units and breaks primary ties by ascending ID. The result contains row offsets. Dart retains ownership of the original rows. For mixed scales, very large integers and string IDs, Rust-only builds send extended keys to Rust, preserving the exact decimal digits. Other builds can use the portable typed comparator.
- **Limits.** Calls are synchronous. Inputs over 16 MiB, values beyond the native nesting budget of 64 and unsupported request objects raise FormatException in Rust-only applications. Other applications retain the Dart fallback for these cases. Rejected QueryX data raises FormatException. Native buffers use [explicit ownership](src/ffi.rs) and are freed in Dart finally blocks. The little-endian interop format is private to JCore.

## Verify

Run from the repository root with Rustup's Cargo on PATH. The native verification script runs the default and Rust-only suites, Dart tests and static analysis. Browser checks need Chrome.

```sh
(cd dart && dart pub get)
./verify_jcore.sh
(cd rust/client && cargo fmt --check && cargo clippy --all-targets --locked -- -D warnings)
cd dart
dart test -p chrome -r expanded test/processing_test.dart test/processing_accuracy_test.dart test/data_model_test.dart test/model_query_response_test.dart test/jux/collection_query_test.dart test/jcore_test.dart
```

For an AOT comparison on the same native host, run from `dart/`.

```sh
dart build cli -t benchmark/processing.dart -o .dart_tool/processing-bench
.dart_tool/processing-bench/bundle/bin/processing
```

The [benchmark](../../dart/benchmark/processing.dart) uses synthetic TableX and invoice responses, checks projected metadata, cell values, types and scale, alternates the two implementations and reports median and p95 after eight warmups. The `+keys` cases also materialize keyed rows. Timings include transfer and model construction. They exclude transport, server time and rendering.
