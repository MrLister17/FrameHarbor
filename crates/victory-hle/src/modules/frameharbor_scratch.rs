//! FrameHarbor's opt-in bound on retained DirectStorage scratch memory.
use std::cell::RefCell;
use std::thread::LocalKey;

const DEFAULT_BYTES: usize = 16 << 20;

pub(super) fn limit_from_mib(value: Option<&str>) -> usize {
    match value.and_then(|s| s.trim().parse::<usize>().ok()) {
        Some(mib @ 0..=16) => mib << 20,
        _ => DEFAULT_BYTES,
    }
}

/// Large or nested requests use temporary storage, not the retained cache.
/// The callback always receives the full requested slice. No job is dropped.
pub(super) fn with_scratch<R>(
    buffer: &'static LocalKey<RefCell<Vec<u8>>>,
    len: usize,
    limit: usize,
    f: impl FnOnce(&mut [u8]) -> R,
) -> R {
    buffer.with(|cell| match cell.try_borrow_mut() {
        Ok(mut kept) if len <= limit => {
            if kept.len() < len {
                if limit < DEFAULT_BYTES {
                    // Avoid geometric growth beyond the chosen limit.
                    let additional = len - kept.len();
                    kept.reserve_exact(additional);
                }
                kept.resize(len, 0);
            }
            f(&mut kept[..len])
        }
        _ => f(&mut vec![0; len]),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    thread_local! { static CACHE: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) }; }

    #[test]
    fn parses_cap_and_falls_back_on_invalid_input() {
        assert_eq!(limit_from_mib(Some(" 2 ")), 2 << 20);
        assert_eq!(limit_from_mib(Some("0")), 0);
        for value in [None, Some("-1"), Some("17"), Some("not a number")] {
            assert_eq!(limit_from_mib(value), 16 << 20);
        }
    }

    #[test]
    fn oversized_request_does_not_grow_the_retained_cache() {
        with_scratch(&CACHE, 32, 64, |out| out.fill(7));
        with_scratch(&CACHE, 4096, 64, |out| {
            assert_eq!(out.len(), 4096);
            out[4095] = 9;
        });
        assert_eq!(CACHE.with(|c| c.borrow().capacity()), 32);
        with_scratch(&CACHE, 48, 64, |out| {
            assert_eq!(&out[..32], &[7; 32]);
            assert_eq!(&out[32..], &[0; 16]);
        });
        assert!(CACHE.with(|c| c.borrow().capacity()) <= 64);
    }

    #[test]
    fn nested_access_does_not_overwrite_the_live_buffer() {
        with_scratch(&CACHE, 32, 64, |outer| {
            outer.fill(7);
            with_scratch(&CACHE, 32, 64, |inner| inner.fill(9));
            assert_eq!(outer, &[7; 32]);
        });
    }

    #[test]
    fn zero_limit_keeps_no_scratch() {
        with_scratch(&CACHE, 800, 0, |out| assert_eq!(out.len(), 800));
        assert_eq!(CACHE.with(|c| c.borrow().capacity()), 0);
    }
}
