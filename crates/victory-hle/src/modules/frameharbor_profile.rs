//! Fixed-size, opt-in request phase histograms for the streaming trace.
//! All aggregation and logging happen outside the scheduler mutex.
use std::sync::Mutex;
use std::time::{Duration, Instant};

use super::Scheduler;

// Inclusive upper bounds, then an overflow bucket. Counts use elapsed wall time.
const LIMITS_US: [u64; 10] = [100, 500, 1_000, 2_000, 5_000, 10_000, 20_000, 50_000, 100_000, 500_000];
const BUCKETS: usize = LIMITS_US.len() + 1;
const PHASES: usize = 5;

#[derive(Default)]
struct Window {
    bins: [[u64; BUCKETS]; PHASES],
    completed: u64,
}

impl Window {
    fn add(&mut self, phases: [Option<Duration>; PHASES]) {
        self.completed += 1;
        for (bins, span) in self.bins.iter_mut().zip(phases) {
            if let Some(span) = span {
                let bucket = LIMITS_US.partition_point(|&limit| Duration::from_micros(limit) < span);
                bins[bucket] += 1;
            }
        }
    }
}

static WINDOW: Mutex<Window> = Mutex::new(Window { bins: [[0; BUCKETS]; PHASES], completed: 0 });

pub(super) fn record(phases: [Option<Duration>; PHASES]) {
    WINDOW.lock().unwrap_or_else(|e| e.into_inner()).add(phases);
}

pub(super) fn report(scheduler: &'static Scheduler) {
    tracing::info!(target: "frameharbor", bucket_upper_us = ?LIMITS_US, "FrameHarbor: stream histogram bounds (last bucket is overflow)");
    let mut last = Instant::now();
    let mut had_work = false;
    loop {
        std::thread::sleep(Duration::from_secs(1));
        let (window, now) = {
            let mut guard = WINDOW.lock().unwrap_or_else(|e| e.into_inner());
            (std::mem::take(&mut *guard), Instant::now())
        };
        let backlog = {
            let guard = scheduler.lock();
            guard.profile_backlog(Instant::now())
        };
        let has_work = window.completed != 0 || backlog.queued != 0 || backlog.running != 0;
        if has_work || had_work {
            tracing::info!(
                target: "frameharbor",
                interval_ms = now.duration_since(last).as_millis() as u64,
                completed = window.completed,
                queued = backlog.queued,
                running = backlog.running,
                oldest_outstanding_ms = backlog.oldest_ms,
                queue_wait = ?window.bins[0],
                read = ?window.bins[1],
                decode = ?window.bins[2],
                completion_lock_wait = ?window.bins[3],
                finish = ?window.bins[4],
                "FrameHarbor: streaming phase histogram"
            );
        }
        last = now;
        had_work = has_work;
    }
}

#[derive(Debug, Default, PartialEq, Eq)]
pub(super) struct Backlog {
    pub queued: usize,
    pub running: usize,
    pub oldest_ms: u64,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frameharbor_histogram_counts_bursts_and_inclusive_bounds() {
        let mut w = Window::default();
        for _ in 0..250 {
            w.add([
                Some(Duration::from_micros(100)),
                Some(Duration::from_nanos(100_001)),
                Some(Duration::ZERO),
                Some(Duration::from_millis(500)),
                Some(Duration::from_millis(501)),
            ]);
        }
        w.add([None, Some(Duration::from_millis(3)), None, None, None]);
        assert_eq!(w.completed, 251);
        assert_eq!(w.bins[0][0], 250);
        assert_eq!(w.bins[1][1], 250);
        assert_eq!(w.bins[1][4], 1);
        assert_eq!(w.bins[2][0], 250);
        assert_eq!(w.bins[3][9], 250);
        assert_eq!(w.bins[4][10], 250);
        assert_eq!(std::mem::take(&mut w).completed, 251);
        assert_eq!(w.bins, [[0; BUCKETS]; PHASES]);
    }
}
