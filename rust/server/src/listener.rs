use axum::Router;
use hyper::{
    server::conn::http1,
    service::{Service, service_fn},
};
use hyper_util::{
    rt::{TokioIo, TokioTimer},
    service::TowerToHyperService,
};
use std::{future::Future, io, net::IpAddr, time::Duration};
use tokio::{
    net::{TcpListener, TcpStream},
    sync::watch,
    task::JoinSet,
    time::timeout,
};
use tokio_io_timeout::TimeoutStream;

/// HTTP/1 limits. Routes choose their own body limits with [crate::read_body].
#[derive(Clone, Copy, Debug)]
pub struct HttpLimits {
    /// Stop accepting while this many connection tasks are live.
    pub max_connections: usize,
    /// Maximum header count per request.
    pub max_headers: usize,
    /// Hyper parser buffer size in bytes, at least 8192.
    pub max_buffer: usize,
    /// Total time for a request header.
    pub header_timeout: Duration,
    /// Maximum time without progress on a pending socket read or write.
    pub io_timeout: Duration,
    /// Grace period for in-flight requests after the listener closes.
    pub drain_timeout: Duration,
}

impl Default for HttpLimits {
    fn default() -> Self {
        Self {
            max_connections: 512,
            max_headers: 100,
            max_buffer: 1 << 20,
            header_timeout: Duration::from_secs(5),
            io_timeout: Duration::from_secs(120),
            drain_timeout: Duration::from_secs(10),
        }
    }
}

/// Connection task outcomes. Normal client disconnects are handled by Hyper.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct ShutdownReport {
    /// Number of panicked or unexpectedly cancelled connection tasks.
    pub task_failures: usize,
    /// Whether the grace period expired and forced cancellation was requested.
    pub drain_expired: bool,
}

/// Wait for Ctrl-C or, on Unix, SIGTERM. Signal registration errors are returned.
pub async fn shutdown_signal() -> io::Result<()> {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{SignalKind, signal};
        let mut term = signal(SignalKind::terminate())?;
        tokio::select! {
            _ = term.recv() => Ok(()),
            result = tokio::signal::ctrl_c() => result,
        }
    }
    #[cfg(not(unix))]
    tokio::signal::ctrl_c().await
}

/// Serve an Axum router with the canonical socket peer IP in request extensions.
/// Stop accepting on shutdown or listener error. Drain connections, then abort
/// and join any remaining handlers before returning. Handlers must yield to Tokio.
pub async fn serve(
    listener: TcpListener,
    app: Router,
    limits: HttpLimits,
    shutdown: impl Future<Output = ()>,
) -> io::Result<ShutdownReport> {
    if limits.max_connections == 0
        || limits.max_headers == 0
        || limits.max_buffer < 8192
        || limits.header_timeout.is_zero()
        || limits.io_timeout.is_zero()
    {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "invalid HTTP limits",
        ));
    }
    let mut connections = JoinSet::new();
    let (stop, rx) = watch::channel(());
    let mut report = ShutdownReport::default();
    tokio::pin!(shutdown);
    let result = loop {
        tokio::select! {
            biased;
            _ = &mut shutdown => break Ok(()),
            Some(result) = connections.join_next(), if !connections.is_empty() => {
                report.task_failures += usize::from(result.is_err());
            }
            accepted = listener.accept(), if connections.len() < limits.max_connections => {
                let (stream, peer) = match accepted {
                    Ok(pair) => pair,
                    Err(e) if e.kind() == io::ErrorKind::ConnectionAborted => continue,
                    Err(e) => break Err(e),
                };
                connections.spawn(handle(stream, peer.ip().to_canonical(), app.clone(), limits, rx.clone()));
            }
        }
    };
    drop(listener);
    let _ = stop.send(());
    let drain = async {
        while let Some(result) = connections.join_next().await {
            report.task_failures += usize::from(result.is_err());
        }
    };
    if timeout(limits.drain_timeout, drain).await.is_err() {
        report.drain_expired = true;
        connections.shutdown().await;
    }
    result.map(|()| report)
}

async fn handle(
    stream: TcpStream,
    peer: IpAddr,
    app: Router,
    limits: HttpLimits,
    mut stop: watch::Receiver<()>,
) {
    let mut stream = TimeoutStream::new(stream);
    stream.set_read_timeout(Some(limits.io_timeout));
    stream.set_write_timeout(Some(limits.io_timeout));
    let stream = TokioIo::new(Box::pin(stream));
    let mut builder = http1::Builder::new();
    builder
        .timer(TokioTimer::new())
        .header_read_timeout(limits.header_timeout)
        .max_headers(limits.max_headers)
        .max_buf_size(limits.max_buffer);
    let service = TowerToHyperService::new(app);
    let connection = builder.serve_connection(
        stream,
        service_fn(move |mut req| {
            req.extensions_mut().insert(peer);
            service.call(req)
        }),
    );
    tokio::pin!(connection);
    tokio::select! {
        biased;
        _ = stop.changed() => {
            connection.as_mut().graceful_shutdown();
            let _ = connection.await;
        }
        _ = &mut connection => {}
    }
}
