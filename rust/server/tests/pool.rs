use deadpool::managed::{Manager, Metrics, PoolError, RecycleResult, TimeoutType};
use jcore_server::PoolLimits;
use std::{convert::Infallible, future::pending, sync::Arc, time::Duration};
use tokio::time::Instant;

#[derive(Default)]
struct TestManager {
    stall_create: bool,
    stall_recycle: bool,
}

impl Manager for TestManager {
    type Type = Arc<()>;
    type Error = Infallible;

    async fn create(&self) -> Result<Self::Type, Self::Error> {
        if self.stall_create {
            pending::<()>().await;
        }
        Ok(Arc::new(()))
    }

    async fn recycle(&self, _: &mut Self::Type, _: &Metrics) -> RecycleResult<Self::Error> {
        if self.stall_recycle {
            pending::<()>().await;
        }
        Ok(())
    }
}

fn limits() -> PoolLimits {
    PoolLimits {
        capacity: 1,
        ..PoolLimits::default()
    }
}

#[test]
fn invalid_limits_are_rejected_before_allocation() {
    for invalid in [
        PoolLimits {
            capacity: 0,
            ..limits()
        },
        PoolLimits {
            create: Duration::ZERO,
            ..limits()
        },
        PoolLimits {
            recycle: Duration::ZERO,
            ..limits()
        },
    ] {
        assert!(invalid.build(TestManager::default()).is_err());
    }
}

#[tokio::test(start_paused = true)]
async fn saturated_pool_times_out_and_reuses_the_released_slot() {
    for wait in [Duration::ZERO, Duration::from_secs(2)] {
        let pool = PoolLimits { wait, ..limits() }
            .build(TestManager::default())
            .unwrap();
        let held = pool.get().await.unwrap();
        let original = Arc::downgrade(&held);
        let start = Instant::now();
        assert!(matches!(
            pool.get().await,
            Err(PoolError::Timeout(TimeoutType::Wait))
        ));
        assert_eq!(start.elapsed(), wait);
        assert_eq!(pool.status().waiting, 0);
        drop(held);
        let next = pool.get().await.unwrap();
        assert!(Arc::ptr_eq(&original.upgrade().unwrap(), &next));
        drop(next);
        pool.close();
        assert!(original.upgrade().is_none());
    }
}

#[tokio::test(start_paused = true)]
async fn close_wakes_waiters_and_discards_returned_connections() {
    let pool = limits().build(TestManager::default()).unwrap();
    let held = pool.get().await.unwrap();
    let original = Arc::downgrade(&held);
    let mut waiter = std::pin::pin!(pool.get());
    assert!(futures_util::poll!(&mut waiter).is_pending());
    assert_eq!(pool.status().waiting, 1);
    pool.close();
    assert!(matches!(waiter.await, Err(PoolError::Closed)));
    assert!(matches!(pool.get().await, Err(PoolError::Closed)));
    drop(held);
    assert_eq!(pool.status().size, 0);
    assert!(original.upgrade().is_none());
}

#[tokio::test(start_paused = true)]
async fn stalled_creation_releases_capacity_and_stalled_recycling_replaces_the_client() {
    let pool = limits()
        .build(TestManager {
            stall_create: true,
            ..Default::default()
        })
        .unwrap();
    for _ in 0..2 {
        let start = Instant::now();
        assert!(matches!(
            pool.get().await,
            Err(PoolError::Timeout(TimeoutType::Create))
        ));
        assert_eq!(start.elapsed(), limits().create);
        assert_eq!(pool.status().size, 0);
    }
    let pool = limits()
        .build(TestManager {
            stall_recycle: true,
            ..Default::default()
        })
        .unwrap();
    let original = Arc::downgrade(&pool.get().await.unwrap());
    let start = Instant::now();
    let _replacement = pool.get().await.unwrap();
    assert_eq!(start.elapsed(), limits().recycle);
    assert!(original.upgrade().is_none());
    assert_eq!(pool.status().size, 1);
}
