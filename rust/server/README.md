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

## Verification

Run from this directory with Rustup. The tests use loopback sockets and
an in-memory manager. They need no database or credentials.

```sh
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
cargo build --release --locked
cargo test --release --locked
cargo tree --locked --edges normal,build --target all
```

The [standalone CI job](../../.github/workflows/rust-server.yml) checks out
only this crate. The [repository script](../../verify_jcore.sh) also runs
client and Dart checks. R3 used a disposable AIXHub build to test the
server utilities with PostgreSQL. The [migration plan](../../docs/architecture/rust-boundaries.md)
reserves authentication mechanics for R4 and production adoption for R5.
