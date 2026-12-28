use axum::{Extension, Router, routing::get};
use jcore_server::{HttpLimits, ShutdownReport, serve};
use std::{
    future::pending,
    io,
    net::{IpAddr, SocketAddr},
    sync::Arc,
    time::Duration,
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::{TcpListener, TcpStream},
    sync::{Notify, oneshot},
    task::JoinHandle,
    time::timeout,
};

const BOUND: Duration = Duration::from_secs(5);
const SHORT: Duration = Duration::from_millis(100);
const GET: &[u8] = b"GET / HTTP/1.1\r\nHost: local\r\nConnection: close\r\n\r\n";

struct Server {
    addr: SocketAddr,
    stop: oneshot::Sender<()>,
    task: JoinHandle<io::Result<ShutdownReport>>,
}

impl Server {
    async fn start(app: Router, limits: HttpLimits) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let (stop, rx) = oneshot::channel();
        let task = tokio::spawn(serve(listener, app, limits, async {
            let _ = rx.await;
        }));
        Self { addr, stop, task }
    }

    async fn send(&self, bytes: &[u8]) -> TcpStream {
        let mut stream = TcpStream::connect(self.addr).await.unwrap();
        stream.write_all(bytes).await.unwrap();
        stream
    }

    async fn shutdown(self) -> ShutdownReport {
        self.stop.send(()).unwrap();
        let report = timeout(BOUND, self.task).await.unwrap().unwrap().unwrap();
        assert!(TcpStream::connect(self.addr).await.is_err());
        report
    }
}

async fn response(mut stream: TcpStream) -> String {
    let mut bytes = String::new();
    timeout(BOUND, stream.read_to_string(&mut bytes))
        .await
        .unwrap()
        .unwrap();
    bytes
}

fn echo_peer() -> Router {
    Router::new().route(
        "/",
        get(|Extension(ip): Extension<IpAddr>| async move { ip.to_string() }),
    )
}

#[tokio::test]
async fn invalid_configuration_fails_before_accept() {
    for limits in [
        HttpLimits {
            max_connections: 0,
            ..Default::default()
        },
        HttpLimits {
            max_buffer: 8191,
            ..Default::default()
        },
        HttpLimits {
            max_headers: 0,
            ..Default::default()
        },
        HttpLimits {
            header_timeout: Duration::ZERO,
            ..Default::default()
        },
        HttpLimits {
            io_timeout: Duration::ZERO,
            ..Default::default()
        },
    ] {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let err = serve(listener, Router::new(), limits, async {})
            .await
            .unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::InvalidInput);
    }
}

#[tokio::test]
async fn parser_bounds_and_peer_extension() {
    let server = Server::start(
        echo_peer(),
        HttpLimits {
            max_headers: 2,
            max_buffer: 8192,
            ..Default::default()
        },
    )
    .await;
    let extra = b"GET / HTTP/1.1\r\nHost: local\r\nConnection: close\r\nX: 1\r\n\r\n";
    // Fill the parser buffer with an unfinished header. Surplus bytes can
    // cause a TCP reset on close before the client reads the 431.
    let mut large = b"GET / HTTP/1.1\r\nHost: ".to_vec();
    large.resize(8192, b'x');
    for bytes in [extra.as_slice(), large.as_slice()] {
        assert!(
            response(server.send(bytes).await)
                .await
                .starts_with("HTTP/1.1 431")
        );
    }
    let ok = response(server.send(GET).await).await;
    assert!(ok.starts_with("HTTP/1.1 200"));
    assert!(ok.ends_with("127.0.0.1"));
    assert_eq!(server.shutdown().await, ShutdownReport::default());
}

#[tokio::test]
async fn incomplete_headers_release_capacity_on_either_deadline() {
    for limits in [
        HttpLimits {
            header_timeout: SHORT,
            ..Default::default()
        },
        HttpLimits {
            io_timeout: SHORT,
            header_timeout: BOUND * 2,
            ..Default::default()
        },
    ] {
        let server = Server::start(
            echo_peer(),
            HttpLimits {
                max_connections: 1,
                ..limits
            },
        )
        .await;
        assert!(
            response(server.send(b"GET / HTTP/1.1\r\nHost:").await)
                .await
                .is_empty()
        );
        assert!(
            response(server.send(GET).await)
                .await
                .ends_with("127.0.0.1")
        );
        assert_eq!(server.shutdown().await, ShutdownReport::default());
    }
}

#[tokio::test]
async fn overload_waits_for_capacity_then_shutdown_drains_inflight_work() {
    let entered = Arc::new(Notify::new());
    let release = Arc::new(Notify::new());
    let app = Router::new().route(
        "/",
        get({
            let entered = entered.clone();
            let release = release.clone();
            move || async move {
                entered.notify_one();
                release.notified().await;
                "finished"
            }
        }),
    );
    let server = Server::start(
        app,
        HttpLimits {
            max_connections: 1,
            ..Default::default()
        },
    )
    .await;
    let first = server.send(GET).await;
    timeout(BOUND, entered.notified()).await.unwrap();
    let second = server.send(GET).await;
    assert!(timeout(SHORT, entered.notified()).await.is_err());
    release.notify_one();
    assert!(response(first).await.ends_with("finished"));
    timeout(BOUND, entered.notified()).await.unwrap();

    let shutdown = server.shutdown();
    tokio::pin!(shutdown);
    assert!(timeout(SHORT, &mut shutdown).await.is_err());
    release.notify_one();
    assert!(response(second).await.ends_with("finished"));
    assert_eq!(shutdown.await, ShutdownReport::default());
}

#[tokio::test]
async fn drain_deadline_cancels_and_joins_the_handler() {
    let entered = Arc::new(Notify::new());
    let guard = Arc::new(());
    let live = Arc::downgrade(&guard);
    let app = Router::new().route(
        "/",
        get({
            let entered = entered.clone();
            move || async move {
                let _guard = guard;
                entered.notify_one();
                pending::<String>().await
            }
        }),
    );
    let server = Server::start(
        app,
        HttpLimits {
            drain_timeout: SHORT,
            ..Default::default()
        },
    )
    .await;
    let _client = server.send(GET).await;
    timeout(BOUND, entered.notified()).await.unwrap();
    assert!(live.upgrade().is_some());
    let report = server.shutdown().await;
    assert!(report.drain_expired);
    assert_eq!(report.task_failures, 0);
    assert!(live.upgrade().is_none());
}
