# JCore server utilities

`jcore_server` is a standalone Rust library for Axum services on Tokio.
It has its own lockfile and host toolchain. It builds without Flutter,
Dart, the native client, a database driver or an AIX checkout.

## HTTP

Pass a bound Tokio listener, an Axum router, `HttpLimits` and a shutdown
future to `serve`. The router receives the canonical socket peer as an
`IpAddr` extension. Applications decide whether to trust proxy headers
and apply their own origin, authentication, release and scope checks.

| Default | Effect |
| --- | --- |
| 512 live connections | Pause acceptance at capacity. Pending clients wait in the OS backlog. |
| 100 headers, 1 MiB parser buffer | Bound HTTP/1 parsing before routing. The minimum buffer is 8 KiB. |
| 5 seconds | Deadline to read a request header. |
| 120 seconds | Timeout for a stalled socket read or write. |
| 10 seconds | Grace period for active requests during shutdown. |

Routes call `read_body(body, max_bytes, deadline)` with their own byte limit
and total read deadline. The reader counts bytes across frames. It drops
partial data and the stream on failure. `BodyError` implements `IntoResponse`
and uses the [grouped error format](../../docs/architecture/query-response-contract.md#result).
Invalid streams return 400, elapsed deadlines 408 and oversized bodies 413.
Use `error(status, message)` with public static messages. HTTP parser errors
can occur before the router runs and do not carry a JSON envelope.

The shutdown future may use `shutdown_signal()` for Ctrl-C or Unix SIGTERM.
Handle signal registration errors in the application. The listener closes
before draining. At the deadline the server cancels and joins remaining
tasks. `ShutdownReport` records task failures and forced shutdown.
Cancellation is cooperative, so keep blocking work off the async executor.

## Connection pools

`PoolLimits::default().build(manager)` accepts a Deadpool manager and returns
a lazy Tokio pool. The application configures transport security and supplies
the manager. It owns connection options, credentials, readiness SQL,
transactions, maintenance workers and access policy.

The default capacity is 25. Queueing is limited to 30 seconds, creation
and recycling to 5 seconds each. A zero queue timeout requests immediate
rejection on saturation. A failed recycle discards the connection and can
lead to a new creation attempt. These are independent deadlines. Retain
an outer deadline for the complete operation. After the listener drains,
stop any pool users and call `pool.close()` to wake waiters, discard idle
connections and retire outstanding connections when returned.

## Authentication

The [auth module](src/auth.rs) has no database, route or account model.
The application chooses a token prefix and a password work budget. Keep
one shared `Bcrypt` instance per budget. These primitives cover two steps.

1. `TokenFormat::issue` returns a bearer value and its `SessionKey`. Deliver
   the value once and store only `key.digest()`. The token contains 32
   random bytes encoded as unpadded base64url after the prefix. The digest
   covers the entire token and uses `sha256:` plus unpadded base64url.
   `bearer` requires exactly one Authorization header, the literal
   `Bearer ` scheme and a canonical token. A key still requires a lookup,
   expiry and revocation checks and application authorization.
2. `Bcrypt::check` compares a password against a snapshot of the stored
   hash and optionally hashes a replacement after a match. It accepts
   bcrypt versions 2a, 2b and 2y within the caller's cost range. Missing
   or unsupported hashes trigger dummy work at the configured write cost.
   Empty passwords, embedded NULs and inputs above 72 UTF-8 bytes fail
   before hashing. Keep credentials, keys and hashes out of logs.

Release the database connection before waiting for bcrypt. A blocking
worker holds its permit through completion even if the caller times out.
Set an outer request deadline. Recheck the account, hash and session under
lock before applying a result. The application owns password rules, session
lifetime, revocation, rate limits, trusted proxies, audits and all access
decisions.

## Verification

Run from this directory with Rustup. The tests use loopback sockets and
an in-memory manager, plus synthetic token and password fixtures. They need
no database or configured credentials.

```sh
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
cargo build --release --locked
cargo test --release --locked
cargo tree --locked --edges normal,build --target all
```

The [standalone CI job](../../.github/workflows/rust-server.yml) checks out
only this crate. The [repository script](../../verify_jcore.sh) also runs
client and Dart checks. R3 and R4 used disposable AIXHub builds to
test server utilities and authentication with PostgreSQL. The R4 adapter
selected the existing application prefix, cost range 4 through 16, write
cost 12 and at most eight workers. R5 links the crate into AIXHub via a
sibling path dependency.
The application can move an owned storage key into a query with
`SessionKey::into_digest`. The
[migration plan](../../docs/architecture/rust-boundaries.md) records the
separate client and server responsibilities.
