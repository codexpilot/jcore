# Shared QueryX responses

The [manifest](cases.json) names complete UTF-8 responses for the
[grouped JSON contract](../../docs/architecture/query-response-contract.md).
Read each response as bytes. Parsing through a floating-point JSON object
first can lose digits or trailing zeros.

* `groups` lists model IDs, fields in projection order and expected cells.
  The manifest uses text for exact numeric expectations and JSON null for
  explicit nulls. The responses use **unquoted JSON numbers**. A null field
  must still have a key. An empty group must retain its projection.
* `status` and `error` specify the HTTP failure and exact client message.
* `reject` marks malformed input. The server must reject the result before
  responding successfully. The client must reject the corresponding bytes.

[numbers.json](numbers.json) uses the ID and amount from the
[earlier vectors](../../docs/architecture/query-response-vectors.json)
in codec 8118. It adds both signed 64-bit limits and scaled decimals.
[grouped.json](grouped.json) reverses some object keys so that consumers
must use the descriptor order. The fixtures leave release negotiation,
domain checks, permissions and session policy to AIX.

## Run from the JCore root

```sh
(cd rust/client && cargo test --release --locked --features rust-only shared_queryx_contracts)
(cd dart && dart pub get && dart test test/queryx_contract_test.dart)
(cd ../aix/aixhub && cargo test --locked --bin aixhub shared_queryx_contracts -- --ignored --nocapture)
```

The Rust client checks its private typed output. The Dart VM test checks
the FFI adapter, including `BigInt` and `Numeric`, and requires each JSON
fixture to appear exactly once. AIXHub takes projection metadata from each
case, passes the database portion through its result validator and checks
the Axum response. Set `JCORE_CONTRACTS_DIR` to an absolute path ending in
`contracts` when running AIXHub with a non-sibling checkout. The server
build and the default server tests work without a JCore checkout.
