//! Opt-in admission control for speculative texture uploads. It does not
//! budget game allocations, GPU residency, or synchronous texture requests.

use std::cell::Cell;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

const MIB: u64 = 1 << 20;

pub(crate) fn prefetch_limit() -> Option<u64> {
    static LIMIT: OnceLock<Option<u64>> = OnceLock::new();
    *LIMIT.get_or_init(|| {
        std::env::var("VICTORY_FRAMEHARBOR_PREFETCH_MIB").ok()
            .and_then(|v| v.trim().parse::<u64>().ok())
            .filter(|&v| v != 0)
            .map(|v| v.clamp(16, 1024) * MIB)
    })
}

thread_local! {
    static SPECULATIVE: Cell<bool> = const { Cell::new(false) };
}

pub(crate) fn with_prefetch<T>(enabled: bool, f: impl FnOnce() -> T) -> T {
    let old = SPECULATIVE.replace(enabled);
    struct Restore(bool);
    impl Drop for Restore {
        fn drop(&mut self) { SPECULATIVE.set(self.0); }
    }
    let _restore = Restore(old);
    f()
}

pub(crate) struct Reservation<'a> {
    used: &'a AtomicU64,
    bytes: u64,
}

impl Drop for Reservation<'_> {
    fn drop(&mut self) { self.used.fetch_sub(self.bytes, Relaxed); }
}

fn reserve(used: &AtomicU64, bytes: u64, limit: u64) -> Option<Reservation<'_>> {
    // One oversize texture can proceed when alone; otherwise a bindless
    // texture larger than the limit could never become visible.
    used.fetch_update(Relaxed, Relaxed, |live| {
        live.checked_add(bytes).filter(|&next| live == 0 || next <= limit)
    }).ok()?;
    Some(Reservation { used, bytes })
}

pub(crate) fn reserve_prefetch(bytes: u64) -> Result<Option<Reservation<'static>>, ()> {
    static LIVE: AtomicU64 = AtomicU64::new(0);
    match prefetch_limit().filter(|_| SPECULATIVE.get()) {
        Some(limit) => reserve(&LIVE, bytes, limit).map(Some).ok_or(()),
        None => Ok(None),
    }
}

/// Service low-priority rechecks without allowing a large recheck backlog
/// to take over the front of the queue. Preserve order within each class.
pub(crate) fn prioritize<T>(active: Vec<T>, idle: Vec<T>, max: usize) -> Vec<T> {
    let mut out = Vec::with_capacity(max.min(active.len().saturating_add(idle.len())));
    let mut active = active.into_iter();
    let mut idle = idle.into_iter();
    for index in 0..max {
        let next = if index % 4 == 3 {
            idle.next().or_else(|| active.next())
        } else {
            active.next().or_else(|| idle.next())
        };
        match next {
            Some(value) => out.push(value),
            None => break,
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frameharbor_reservation_checks_total_and_releases_on_drop() {
        let used = AtomicU64::new(0);
        let a = reserve(&used, 48, 128).unwrap();
        let b = reserve(&used, 80, 128).unwrap();
        assert!(reserve(&used, 1, 128).is_none());
        drop(a);
        assert!(reserve(&used, 49, 128).is_none());
        assert!(reserve(&used, 48, 128).is_some());
        drop(b);
        assert_eq!(used.load(Relaxed), 0);
    }

    #[test]
    fn frameharbor_oversize_can_progress_alone() {
        let used = AtomicU64::new(0);
        let first = reserve(&used, 1, 128).unwrap();
        assert!(reserve(&used, 129, 128).is_none());
        drop(first);
        let big = reserve(&used, 129, 128).unwrap();
        assert!(reserve(&used, 1, 128).is_none());
        drop(big);
        assert!(reserve(&used, 128, 128).is_some());
    }

    #[test]
    fn frameharbor_prioritizes_active_but_does_not_starve_idle() {
        assert_eq!(prioritize(vec![1, 2, 3, 4, 5, 6], vec![8, 9], 8), [1, 2, 3, 8, 4, 5, 6, 9]);
        assert_eq!(prioritize(vec![1], vec![8, 9, 10], 3), [1, 8, 9]);
        assert_eq!(prioritize(vec![1, 2], vec![8], 1), [1]);
    }

    #[test]
    fn frameharbor_prefetch_scope_restores_previous_state() {
        assert!(!SPECULATIVE.get());
        with_prefetch(true, || {
            assert!(SPECULATIVE.get());
            with_prefetch(false, || assert!(!SPECULATIVE.get()));
            assert!(SPECULATIVE.get());
        });
        assert!(!SPECULATIVE.get());
    }
}
