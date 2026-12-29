# Rust for native clients and backend services

**R5, 2026-12-29.** The native client and [server utilities](../../rust/server/README.md)
build independently with their own manifests and lockfiles. The [shared
QueryX fixtures](../../contracts/queryx/README.md) are test inputs only.
AIXHub builds its executable with `jcore_server` from the sibling checkout.
Its own lockfile resolves transitive dependencies. The server library
continues to build and test independently.

## What runs today

| Boundary | Owner and responsibilities | What stays outside |
| --- | --- | --- |
| Native client | [jcore_queryx](../../rust/client/Cargo.toml) builds static and dynamic libraries. Rust decodes QueryX, preserves exact numeric values, encodes requests, filters and sorts. | HTTP, credentials, database drivers and service policy |
| Dart adapter and app | [The adapter](../../dart/lib/src/processing/native.dart) owns interop and buffer release. Dart owns application state, transport and UI through MJUX. ContextStudio and TestApp require Rust at startup. | Server internals and PostgreSQL access |
| Server library | [jcore_server](../../rust/server/Cargo.toml) provides HTTP/1 limits, bounded body reads, public JSON errors, graceful shutdown, bounded Deadpool construction, opaque bearer keys and bounded bcrypt work. | Native client, FFI, Dart, session and password policy, database driver, TLS policy, SQL and domain rules |
| AIXHub | A separate Rust executable owns HTTP routing, session policy, permissions, catalog and query registration, domain scope, database access, import, generation and AI workflows. | Dart, native client buffers and FFI |

The [build hook](../../dart/hook/build.dart) targets `../rust/client` with `--locked`.
The `rust_only` setting enables the `rust-only` Cargo feature. Keep that strict
startup policy for AIX native apps. Dataset and future apps can adopt this
client when integrated. The little-endian buffer stays private to JCore.
QueryX requests and responses use JSON over HTTP.

## Implementation sequence

Keep independent Cargo dependency graphs. A shared fixture directory needs
no runtime dependency in either direction. Measure each change against the
unmodified Rust baseline before proceeding.

| Step | Change | Evidence required |
| --- | --- | --- |
| R1 | Moved the manifest, lockfile, toolchain and sources into `rust/client/`. Updated the Dart hook, scripts, docs and AIX client CI. | Both macOS apps passed strict startup. All seven exports, the buffer ownership code and the locked dependency tree matched the pre-R1 client. |
| R2 | Added [shared response cases](../../contracts/queryx/cases.json) for the [grouped contract](query-response-contract.md). | Client Rust, Dart FFI and AIXHub exercise the same nine cases for exact signed IDs, decimal scale, grouped rows, nulls, empty results, errors and invalid projections. AIX retains version and scope checks. |
| R3 | Extracted [server utilities](../../rust/server/README.md) into a standalone library. | A clean build ran 12 tests covering limits, deadlines, overload, draining and pool cleanup. A disposable AIXHub build exercised the library against PostgreSQL and the Mac mini workload. |
| R4 | Extracted [bearer and password mechanics](../../rust/server/README.md#authentication) for server use. | The isolated crate passed 20 tests. A disposable AIXHub package verified password changes, rollback, revocation, lockout, grants and denials. AIXHub retains session policy, privileges, role checks, row-level security preflight and scope enforcement. |
| R5 | Linked the server library into AIXHub. Registry SQL, catalogs and domain workflows remain in AIX. | Both packaged builds passed credential changes and restore. Cross-version checks verified contract 2 sessions and revocation. Review the [Mac mini measurements](https://github.com/codexpilot/aix/tree/main/benchmarks/aixhub/mac-mini/r5) and keep production cutover on hold while regressions remain unexplained. |
| R6 | Defer APIHub adoption until the JDX contract is settled. | No APIHub implementation or compatibility layer in this work. |

## Serde review

[Serde](https://serde.rs/) and [serde_json](https://docs.rs/serde_json/) are
third-party Rust crates. Serde defines the serialization and deserialization
interfaces. `serde_derive` generates implementations at compile time and
`serde_core` provides the core traits. `serde_json` reads and writes JSON.
The native client and AIXHub enable `derive` and `raw_value`. Keeping numeric
text available lets the client preserve ID precision and decimal scale.
The standalone server library uses `serde_json` to build error responses.

On 2026-12-28 at 13:05 UTC the [JCore lockfile](../../rust/client/Cargo.lock)
(`085c8af`) and AIXHub lockfile (AIX `acab58b`) agreed on all four versions.
An [OSV batch query](https://google.github.io/osv.dev/post-v1-querybatch/)
using each exact `crates.io` package and version returned no matching advisories.

| Packages | Locked version |
| --- | --- |
| `serde`, `serde_core`, `serde_derive` | `1.0.230` |
| `serde_json` | `1.0.157` |

The JSON version includes fixes for [RawValue validation](https://rustsec.org/advisories/RUSTSEC-2026-0649),
[nested value handling](https://rustsec.org/advisories/RUSTSEC-2026-0650)
and [map key error handling](https://rustsec.org/advisories/RUSTSEC-2026-0659).
This snapshot covers four packages only. It cannot establish that the crates,
their dependencies or our use of them are free of bugs.

## Controls and follow-up

- Keep both crates. Review lockfile and feature changes. Run [cargo audit](https://github.com/rustsec/rustsec/blob/main/cargo-audit/README.md) in each trusted crate directory with its committed lockfile. Add pull-request and scheduled scans for both repositories. Record the database revision, findings and any exceptions. Treat stale or incomplete scans as unresolved.
- Retain the [native processing limits](../../rust/client/README.md#processing-contract) of 16 MiB per input and nesting depth 64. Keep [regression tests](../../rust/client/src/tests.rs) for malformed UTF-8, buffers, duplicate keys, projection errors and numeric precision. Extend boundary tests as formats change.
- Keep separate transport and parse limits. ContextStudio now cancels JSON streams above 16 MiB of decoded bytes, including when a length header is absent or misleading. Other hosts must apply their own transport limits. Define file transfer limits separately.
