//! Bounded HTTP/1 and connection pool utilities for server applications.
#![forbid(unsafe_code)]
#![deny(missing_docs)]

mod body;
mod listener;
mod pool;

pub use body::{BodyError, error, read_body};
pub use listener::{HttpLimits, ShutdownReport, serve, shutdown_signal};
pub use pool::PoolLimits;
