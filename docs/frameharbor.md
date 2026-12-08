# FrameHarbor: streaming stalls and memory

This source fork is based on ReVIctory commit
[`ea1c570`](https://github.com/ReTerryDavis/ReVIctory/commit/ea1c5709c10f5687197fc83d6383726b273fbe7f).
It preserves the upstream license and notices. It adds no game executables, game
assets, save files, or gameplay logs. The project's goal is fewer real frame-time
spikes and less retained memory, not a higher frame-generation counter.

## Target hardware

Windows 11, Ryzen 5 5500X3D (12 logical threads), RX 9070 GRE (12 GB VRAM),
and 16 GB DDR4. The profile assigns six DirectStorage workers on that CPU
and leaves graphics choices up to the user. For a baseline use Series S,
the native upscaler, a 30 FPS cap, and frame generation off. Keep the
software page table on unless comparing the legacy streaming path. These
are baseline choices, not a claim that 30 FPS has been achieved.

## What changed

- **Slow-request timing.** Reports time spent in the submitted queue, processing,
  file reads, codecs, waiting for the completion lock, and finishing the request.
  The residual includes writes, mapping, and other work or waits; it is not a CPU
  profile. Slow observations are rate-limited to one per second and printed
  outside the scheduler lock. The profiler does not change request ordering.
- **Adaptive texture catch-up.** The ordinary texture budget is unchanged.
  When enabled, the optional triple-budget background burst needs a recent
  frame-time estimate at or below 40 ms, no low-commit signal, and under 256 MiB
  of live staging. Explicitly budgeted passes and bakes keep upstream behavior.
  These checks govern extra work, not whether the game receives a required asset.
- **Bounded scratch retention.** A worker can borrow an existing source or
  intermediate scratch buffer. An oversized request still gets the complete
  buffer it needs, but the large allocation is temporary. A smaller retention
  limit can increase allocations and page faults. It does not cap total RAM.

The upstream scheduler already implements queues by priority, a limit on
compressed bytes in flight, and in-order completion; FrameHarbor does not add a
second scheduler or change that contract.

## Lessons from upstream

These are experiments and workload-dependent trade-offs, not mistakes attributed
to one person. Credit goes to [ReTerryDavis](https://github.com/ReTerryDavis) and
the [ReVIctory contributors](https://github.com/ReTerryDavis/ReVIctory/graphs/contributors).
The [full upstream credits](../README.md#credits) remain in the README.

| Upstream evidence | FrameHarbor decision |
| --- | --- |
| In [Streaming paths](streaming-paths.md#soft-pages-on-todays-path), waking every worker caused redundant wakeups; starting newer batches sooner did not help when the game retired older batches first. | Keep upstream queue ordering, wake policy and completion contract. Reserve CPU time for the game instead of giving every logical CPU a streaming worker. |
| In [RX 7900 XTX findings](findings.md#measured-and-not-worth-it), extra page-mapping threads and smaller textures did not improve the measured run. | Do not force resolution, mip quality, or renderer thread count through a low-memory profile. Target competing background streaming work instead. |
| [Upstream regression notes](https://github.com/ReTerryDavis/ReVIctory/blob/ea1c5709c10f5687197fc83d6383726b273fbe7f/docs/findings.md#faults-found-and-what-they-were) describe broken water physics when readback was missing and device loss when a texture could be seen before upload. | Preserve readback, resource ordering, the normal upload budget, and required work. Restrict only the extra texture catch-up burst and retained scratch. |
| The [commit guard](../crates/victory-gpu/src/commit.rs) already trims disposable caches near the Windows commit limit. | Reuse that signal. Do not raise pagefile size from the preset or introduce a second cache. |

## Build and enable

On Windows, install the upstream Rust toolchain and Visual Studio C++ Build
Tools. From the repo root:

```powershell
cargo build --locked --release -p victory
```

Use the resulting `target\release\victory.exe` with your own compatible game
files, keeping your existing binary as a fallback. The rebuilt launcher and
in-game FPS caption show **FrameHarbor**. The source build remains named
`victory.exe` for compatibility with the build scripts and launchers. The
[Windows preview ZIP](https://github.com/MrLister17/FrameHarbor/releases)
packages it as `FrameHarbor.exe` with usage notes, license, source commit and
a separate SHA-256 checksum. The preview is unsigned and does not bundle game
files. ReVIctory and FrameHarbor currently share their user settings and cache.
In the runner's
**Settings → Upscaling & Quality**, turn on **FrameHarbor Low Memory**. The profile uses about
half the detected logical CPUs for DirectStorage (at most eight, six on a 12-thread
CPU), runs those workers below normal priority, enables adaptive catch-up, and
retains at most 4 MiB per reusable scratch buffer. It also targets 128 MiB
of live speculative texture staging across the worker and list paths. Initial
loads and partial uploads get priority over periodic rechecks of already
uploaded textures. Required work and explicit budgets are unchanged. It does not change graphics or
the selected streaming path. The scratch cap applies to the software-page-table
path; the legacy path already uses temporary buffers. Fewer workers or smaller
caches can increase texture pop-in or loading time. Turn the preset off to go back.

For diagnosis or to isolate one change, use **Settings → Launch Overrides**.
Explicit overrides win over the preset:

| Override | Effect |
| --- | --- |
| `VICTORY_FRAMEHARBOR_STREAM_PROFILE=1` | Adds one-second phase histograms, outstanding request age and slow-job details when logging is enabled. |
| `VICTORY_FRAMEHARBOR_ADAPTIVE=1` | Restricts texture catch-up bursts under load. |
| `VICTORY_FRAMEHARBOR_PREFETCH_MIB=128` | Limits live speculative staging to 128 MiB and prioritizes unfinished uploads. One oversized texture may run alone to avoid starvation. Set 0 to disable; nonzero values clamp to 16–1024. This is not a cap on total RAM. |
| `VICTORY_FRAMEHARBOR_SCRATCH_MIB=4` | Retains up to 4 MiB per scratch buffer instead of the default 16 MiB. Accepts 0–16. |

Remove an override and restart the runner to revert it. The alternate legacy
streaming path does not use the source/intermediate scratch cache.

## 1080p Performance Preview

In Settings → Display & Output, select **1080p Performance Preview**. It saves
Series S, 1920×1080 output, AMD FSR 3.1 Quality (1280×720 input), 30 FPS
frame pacing, ray tracing and PC High off, software page tables and run logs on.
Frame generation is off for the first measurement. The button does not launch
the game, touch saves, or change Low Memory. Explicit launch overrides still
win; use the launch log to verify the actual sizes.

Follow the [warm-route benchmark](frameharbor-benchmark.md) for exact capture and scoring steps. For the first comparison, hold the rendering preset fixed and alternate Low
Memory **on–off–off–on** after a warm-up pass, restarting the runner between
captures and retaining caches. Use the same save and five-minute route. Record
rendered FPS, p95/p99 frame times, hitches over 100 ms and 500 ms, peak RAM/VRAM,
and whether character and street textures are present at arrival or load late.
Separately, check the same car from several angles to distinguish the known
paint issue from late texture loading. Turn frame generation on separately if
desired and report displayed FPS separately from rendered FPS.

Use a dedicated capture with the optional streaming profiler for repeatable
hitches; keep it off during scored runs. Attribute the delay before changing
worker counts or texture upload policy. Do not promote beyond preview until
the same route is visually complete and close to a steady 30 rendered FPS.

## Launcher cache checks

The launcher keeps one cache check in flight and queues only the most recent
settings when several controls change quickly. A cache check still validates
the active GPU and driver fingerprint, shader stamp, used pipeline list, and
quarantined entries. It reads pipeline records in bounded chunks and counts
them once without sorting. It does not open shader bytecode packs or unpack
bundled upscaler DLLs just to display cache status. Actual warm and play jobs
still use their existing paths. This affects launcher startup and settings
refreshes, not in-game rendering or save handling.

## Runtime startup

Previously used full-screen rendering passes can prepare on the existing
reserved pipeline workers before their first draw. Already-requested work
still has priority and known slow compiles stay throttled. Set
VICTORY_SCREEN_EARLY=0 to restore the old queue order for an A/B comparison.
No frame or screen wait budget, worker count, or graphics preset changes.

A short Enter tap on the foreground game window is held briefly across the
controller-emulation poll so it can confirm the title prompt. Focus loss
or overlay capture clears it. Physical controller input is unchanged.

## Verification and limits

Policy unit tests exercise opt-in behavior, overload boundaries, and scratch
reuse, nesting, and large requests. Synthetic tests cannot prove that an asset
shows up correctly or that the game runs faster. For a real benchmark, compare
the same save and route with a warm cache, unchanged graphics, and frame
generation off. Track stalls over 500 ms, peak process commit, peak working set,
and missing or late assets. Do not treat isolated FPS readings as 1% lows.

## Optional: Larp-AMD alongside FrameHarbor

Extract an [official Larp-AMD release](https://github.com/iceboerg00/larp-amd/releases)
to a separate folder on a local drive. On FrameHarbor's **Play** tab, click
**LARP-AMD** and select that release's `launcher.cmd` the first time.
This opens Larp-AMD's own launcher; it does not start the game automatically.
To change the selected release, use **Settings → Gameplay & Startup → Set
Larp-AMD Location**. The main **Launch** button still uses FrameHarbor. The two
runtimes do not share settings, saves or compiled shader caches through this
integration; the Larp-AMD folder location is the only thing FrameHarbor stores.
