//! A policy for the optional texture catch-up burst, not the normal budget.

pub(super) fn burst(
    enabled: bool,
    due: usize,
    guard: Option<(u64, bool, u64)>,
) -> bool {
    const STAGING_GUARD_BYTES: u64 = 256 << 20;
    enabled && due >= 1024 && guard.is_none_or(|(recent_frame_ms, commit_low, staging_bytes)| {
        recent_frame_ms <= 40 && !commit_low && staging_bytes < STAGING_GUARD_BYTES
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stock_behavior_without_guard() {
        assert!(!burst(true, 1023, None));
        assert!(burst(true, 1024, None));
        assert!(!burst(false, 4096, None));
    }

    #[test]
    fn burst_waits_for_headroom() {
        assert!(burst(true, 1024, Some((40, false, 0))));
        assert!(!burst(true, 1024, Some((41, false, 0))));
        assert!(!burst(true, 1024, Some((33, true, 0))));
        assert!(!burst(true, 1024, Some((33, false, 256 << 20))));
        assert!(burst(true, 1024, Some((33, false, (256 << 20) - 1))));
    }
}
