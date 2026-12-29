//! HTTP/1, authentication and connection pool utilities for server applications.
#![forbid(unsafe_code)]
#![deny(missing_docs)]

pub mod auth;
mod body;
mod listener;
mod pool;

pub use body::{BodyError, error, read_body};
pub use listener::{HttpLimits, ShutdownReport, serve, shutdown_signal};
pub use pool::PoolLimits;
