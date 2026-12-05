# FrameHarbor warm-route benchmark

Use the same preview SHA, driver, save copy and five-minute route on this PC.
Keep the 1080p Performance Preview (720p input, FSR 3.1 Quality, 30 FPS cap,
Series S, RT and PC High off, software page tables on). Turn off both the
launcher and driver frame-generation features. Keep pagefile and other
launch overrides unchanged. Do not use the upstream uncapped scripted cruise
for this visual check.

1. Warm Used, and then do an unscored pass in each mode. Do not clear caches.
2. Alternate Low Memory A (on) versus B (off): A–B–B–A, then B–A–A–B. Restart
   between captures and use the same save. Time startup separately. Keep
   the same quiet spot, face close-up, car entry, drive, and interior entry
   and exit. Record flicker, missing geometry, black frames and how long
   assets take to appear at the same landmarks. Record freezes or incomplete runs.
3. When the play process is ready, capture the five-minute route with the
   [PresentMon console](https://github.com/GameTechDev/PresentMon/blob/main/README-ConsoleApplication.md),
   using its PID rather than the launcher’s. Start the capture just before the
   timed route and use the game’s primary swap chain. Keep dropped presents
   in the capture. These are app frame intervals, not interpolated display FPS:

       PresentMon.exe --process_id 12345 --v1_metrics --timed 302 --terminate_after_timed --output_file A1.csv
       pwsh -File scripts/score-frameharbor-route.ps1 -Csv A1.csv -ProcessId 12345 -SwapChain 0x1234 -StartSeconds 1

   Replace the PID and swap-chain address with the actual values. Use the
   CSV’s TimeInSeconds for the start of the same 300-second route. Score
   each run separately. The timing check does not grade the visuals.
4. Record per-run peak process working set and private bytes, system commit
   and limit, available RAM, hard faults, disk latency/throughput, GPU busy
   time and dedicated VRAM usage against budget. For repeated hitches, use
   an ETW trace to separate asset I/O from pagefile I/O and see whether the
   render thread was waiting for CPU. Keep exact timestamps (same clock)
   for comparing the Windows capture, launcher log and visual checkpoints.

For a separate **unscored** diagnostic run, enable logging and set
VICTORY_FRAMEHARBOR_STREAM_PROFILE=1; optionally add VICTORY_STATS_LOG=1 to
place renderer frame-pacing summaries with >100 and >500 ms counts on the
same log timeline. The profiler reports request samples in roughly one-second
windows and snapshots waiting, running and oldest submitted request age.
Histograms list inclusive upper bounds in microseconds, and end with an
overflow bucket. Read and decode bins include zero for work without that
phase. Queue wait starts at submit, not initial enqueue. Finish is the
scheduler’s completion work, not the game’s later status poll. An empty
histogram with nonzero outstanding work can still be a stall. Leave these
options off for timing-gate runs.

Only test four versus six storage workers if decode competes with the render
thread. Only change texture selection if CPU samples show that its bookkeeping
is a bottleneck. Neither change is part of this preview.

For stable promotion, require four completed warm candidate runs each at
≥29.7 rendered FPS, p95 ≤35 ms, p99 ≤40 ms and no gameplay frame over 100 ms,
plus intact faces and scenery, no regressions, and no freeze or crash.
A 20-minute repeated route must also show no upward memory drift. A short
or visually broken run fails even if its recorded frame timings look good.
