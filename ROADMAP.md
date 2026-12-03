# FrameHarbor roadmap

**Target:** Windows 11, Ryzen 5 5500X3D, Radeon RX 9070 GRE (12 GB), 16 GB DDR4.
**Goal:** sustained real 30 FPS where practical, with fewer streaming freezes
and no increase in peak memory. Compatibility and visual correctness come
before higher FPS. Upstream benchmarks are not FrameHarbor results.

## P0: Make builds easy to use and roll back

- [x] Keep ReVIctory history, license, and contributor credits.
- [x] Add FrameHarbor branding and an opt-in Low Memory profile.
- [x] Add a Windows preview workflow and package with SHA-256 and exact source reference.
- [ ] Confirm the first Windows run is green and that its release ZIP starts on the target PC.
- [ ] Verify upgrade and rollback with old saves and settings. Document what is shared with ReVIctory before changing paths.
- [ ] Add code signing once a signing method and cost are approved. Never ask users to disable Windows protection.

## P1: Measure and fix the biggest stalls

- [ ] Record a repeatable baseline on the target PC: startup, quiet area, dense driving, and an interior transition. Use the same save, route, warm-cache state, settings and driver. Keep frame generation off when measuring real FPS.
- [ ] Compare stock and Low Memory. Log real FPS, p95/p99 frame time, count of frames over 500 ms, peak private commit and working set, and visual regressions.
- [ ] Capture slow asset jobs and separate queue delay, reading, decompression, and completion waits. Optimize the actual slow phase first. Do not drop required loads or change completion order.
- [ ] Measure sensible worker counts and buffer limits on 16 GB. Keep a change only if repeated runs show fewer freezes without higher peak memory or worse missing scenery.
- [ ] Track broken hair, invisible surfaces, audio, and controller compatibility separately. Use synthetic tests or user-local captures; don't put game assets, dumps, saves, or private logs in the public repository.

## P2: Earn wider compatibility and trust

- [ ] Publish a small hardware and driver matrix with separate results for each setup. Mark untested hardware as untested.
- [ ] Add a reproducible issue template: build ID, hardware, settings, steps, expected behavior, and instructions to redact private paths from logs.
- [ ] Document how to build, run tests, reproduce benchmarks and contribute. Keep the source and checksum linked from every preview.
- [ ] Track upstream fixes with attribution and test them before merging. Prefer small patches that can be reverted individually.
- [ ] Promote a stable release only after the target PC repeatedly meets the agreed gameplay, visual and memory criteria.
