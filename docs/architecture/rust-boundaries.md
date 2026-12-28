# Rust for native clients and backend services

**Review, 2026-12-28.** Keep the native client small and independently buildable.
AIXHub already builds separately. The proposed extraction below has no effect
on today's paths, dependencies or release contract.

## What runs today

| Boundary | Owner and responsibilities | What stays outside |
| --- | --- | --- |
| Native client | [jcore_queryx](../../rust/Cargo.toml) builds static and dynamic libraries. Rust decodes QueryX, preserves exact numeric values, encodes requests, filters and sorts. | HTTP, credentials, database drivers and service policy |
| Dart adapter and app | [The adapter](../../dart/lib/src/processing/native.dart) owns interop and buffer release. Dart owns application state, transport and UI through MJUX. ContextStudio and TestApp require Rust at startup. | Server internals and PostgreSQL access |
| AIXHub | A separate Rust executable owns HTTP, sessions, permissions, catalog and query registration, domain scope, database access, import, generation and AI workflows. | Dart, native client buffers and FFI |

The [build hook](../../dart/hook/build.dart) targets `../rust` with `--locked`.
The `rust_only` setting enables the `rust-only` Cargo feature. Keep that strict
startup policy for AIX native apps. Dataset and future apps can adopt this
client when integrated. The little-endian buffer stays private to JCore.
QueryX requests and responses use JSON over HTTP.

## Proposed sequence

Keep independent Cargo dependency graphs. A shared fixture directory needs
no runtime dependency in either direction. Measure each change against the
unmodified Rust baseline before proceeding.

| Step | Change | Evidence required |
| --- | --- | --- |
| R1 | Isolate `rust/client/`. Move the manifest, lockfile and toolchain together. Update the Dart hook, scripts, docs and CI in one change. | Preserve `jcore_queryx`, symbols and buffer ownership. Build both native apps and verify strict startup. Inspect `cargo tree --locked` for server dependencies. |
| R2 | Start a shared `contracts/` fixture suite from the [response contract](query-response-contract.md) and [vectors](query-response-vectors.json). | Run matching cases on both sides for exact 64-bit IDs, scaled decimals, grouped rows, nulls, empty results and errors. Keep application-specific version and scope checks in AIX. |
| R3 | Extract reusable HTTP limits, error handling, shutdown and connection pool utilities into a separate Rust library under `rust/server/`. | Build it independently without FFI or Dart. Test timeouts, overload and cleanup. |
| R4 | Share only reusable authentication mechanics. | AIXHub retains session policy, privileges, role checks, row-level security preflight and scope enforcement. Verify denials as well as successes. |
| R5 | Integrate the library in AIXHub. Keep registry SQL, catalogs and domain workflows in AIX. | Repeat package, restore, client, security and sustained load checks on the same host. Reject unexplained regressions. |
| R6 | Defer APIHub adoption until the JDX contract is settled. | No APIHub implementation or compatibility layer in this work. |

## Serde review

[Serde](https://serde.rs/) and [serde_json](https://docs.rs/serde_json/) are
third-party Rust crates. Serde defines the serialization and deserialization
interfaces. `serde_derive` generates implementations at compile time and
`serde_core` provides the core traits. `serde_json` reads and writes JSON.
Both manifests enable `derive` and `raw_value`. Keeping numeric text available
lets the client preserve ID precision and decimal scale.

On 2026-12-28 at 13:05 UTC the [JCore lockfile](../../rust/Cargo.lock)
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
- Retain the [native processing limits](../../rust/README.md#processing-contract) of 16 MiB per input and nesting depth 64. Keep [regression tests](../../rust/src/tests.rs) for malformed UTF-8, buffers, duplicate keys, projection errors and numeric precision. Extend boundary tests as formats change.
- Enforce separate limits at transport and parse time. A client that buffers the entire response before calling Rust can exhaust memory first. Bound decoded bytes while streaming JSON, cancel on overflow and test missing or misleading length headers. Define file transfer limits separately.
