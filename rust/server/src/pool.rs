use deadpool::{
    Runtime,
    managed::{Manager, Pool},
};
use std::{io, time::Duration};

/// Capacity and independent acquisition deadlines for a Tokio-backed pool.
/// Application code supplies the manager, TLS policy and database settings.
#[derive(Clone, Copy, Debug)]
pub struct PoolLimits {
    /// Maximum number of connections, including checked-out connections.
    pub capacity: u16,
    /// Maximum queue time. Zero selects immediate rejection when full.
    pub wait: Duration,
    /// Time allowed to open a connection.
    pub create: Duration,
    /// Time allowed to validate a returned connection.
    pub recycle: Duration,
}

impl Default for PoolLimits {
    fn default() -> Self {
        Self {
            capacity: 25,
            wait: Duration::from_secs(30),
            create: Duration::from_secs(5),
            recycle: Duration::from_secs(5),
        }
    }
}

impl PoolLimits {
    /// Construct a lazy pool. Keep the request's total deadline around its work.
    /// Call `close()` after draining HTTP handlers to wake waiters and release idle clients.
    pub fn build<M: Manager>(self, manager: M) -> io::Result<Pool<M>> {
        if self.capacity == 0 || self.create.is_zero() || self.recycle.is_zero() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid pool limits",
            ));
        }
        Pool::builder(manager)
            .max_size(usize::from(self.capacity))
            .runtime(Runtime::Tokio1)
            .wait_timeout(Some(self.wait))
            .create_timeout(Some(self.create))
            .recycle_timeout(Some(self.recycle))
            .build()
            .map_err(io::Error::other)
    }
}
