use std::{io, ops::RangeInclusive, sync::Arc};
use tokio::sync::Semaphore;

/// Result of comparing one password against a snapshot of the stored hash.
/// Recheck the account, snapshot and session under lock before committing changes.
#[must_use]
pub enum PasswordCheck {
    /// No match, missing or unsupported hash, or invalid input.
    Invalid,
    /// The current password matched and no replacement was requested.
    Verified,
    /// The current password matched. Only the new hash is returned.
    Replace(String),
}

/// Bounded bcrypt work on Tokio's blocking executor. Share one instance
/// across requests and release any database connection before awaiting it.
pub struct Bcrypt {
    slots: Arc<Semaphore>,
    cost: u32,
    accepted: RangeInclusive<u32>,
}

impl Bcrypt {
    /// Choose the concurrency limit, new hash cost and inclusive range of stored costs.
    /// Reject unusable capacities and costs outside bcrypt's supported range.
    pub fn new(workers: usize, cost: u32, accepted: RangeInclusive<u32>) -> Option<Self> {
        if !(1..=Semaphore::MAX_PERMITS).contains(&workers)
            || *accepted.start() < 4
            || *accepted.end() > 31
            || !accepted.contains(&cost)
        {
            return None;
        }
        Some(Self {
            slots: Arc::new(Semaphore::new(workers)),
            cost,
            accepted,
        })
    }

    /// Check format and cost before starting expensive work. Only verification
    /// can establish a match.
    pub fn supports(&self, hash: &str) -> bool {
        let bytes = hash.as_bytes();
        bytes.len() == 60
            && matches!(&bytes[..4], b"$2a$" | b"$2b$" | b"$2y$")
            && bytes[6] == b'$'
            && bytes[4..6].iter().all(u8::is_ascii_digit)
            && self
                .accepted
                .contains(&u32::from(10 * (bytes[4] - b'0') + bytes[5] - b'0'))
            && bytes[7..]
                .iter()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'/'))
    }

    async fn run<F>(&self, work: F) -> io::Result<PasswordCheck>
    where
        F: FnOnce() -> io::Result<PasswordCheck> + Send + 'static,
    {
        let permit = self
            .slots
            .clone()
            .acquire_owned()
            .await
            .map_err(io::Error::other)?;
        tokio::task::spawn_blocking(move || {
            // Cancelling the request cannot release a running job's slot.
            let _permit = permit;
            work()
        })
        .await
        .map_err(|_| io::Error::other("password worker unavailable"))?
    }

    /// Verify a password and optionally compute a replacement after a match.
    /// Missing and unsupported hashes incur dummy work at the configured cost.
    /// Reject empty, NUL-containing and over-72-byte inputs before bcrypt.
    /// Additional password rules and request deadlines belong to the caller.
    pub async fn check(
        &self,
        password: String,
        stored: Option<String>,
        replacement: Option<String>,
    ) -> io::Result<PasswordCheck> {
        let valid = |s: &str| !s.is_empty() && s.len() <= 72 && !s.contains('\0');
        if !valid(&password) || !replacement.as_deref().is_none_or(valid) {
            return Ok(PasswordCheck::Invalid);
        }
        let stored = stored.filter(|s| self.supports(s));
        let cost = self.cost;
        self.run(move || {
            let hash =
                |s| bcrypt::hash(s, cost).map_err(|_| io::Error::other("bcrypt unavailable"));
            let Some(snapshot) = stored else {
                hash(password)?;
                return Ok(PasswordCheck::Invalid);
            };
            if !bcrypt::verify(password, &snapshot).unwrap_or(false) {
                return Ok(PasswordCheck::Invalid);
            }
            match replacement {
                None => Ok(PasswordCheck::Verified),
                Some(new) => hash(new).map(PasswordCheck::Replace),
            }
        })
        .await
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;
    use tokio::sync::oneshot;

    #[tokio::test]
    async fn cancelled_request_keeps_its_slot_until_blocking_work_finishes() {
        let workers = Arc::new(Bcrypt::new(1, 4, 4..=5).unwrap());
        let (started, running) = oneshot::channel();
        let (release, wait) = mpsc::channel();
        let pool = workers.clone();
        let request = tokio::spawn(async move {
            pool.run(move || {
                started.send(()).unwrap();
                wait.recv().unwrap();
                Ok(PasswordCheck::Verified)
            })
            .await
        });
        running.await.unwrap();
        request.abort();
        assert!(request.await.is_err_and(|e| e.is_cancelled()));
        assert_eq!(workers.slots.available_permits(), 0);
        release.send(()).unwrap();
        let _slot = workers.slots.acquire().await.unwrap();
    }
}
