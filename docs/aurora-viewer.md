# Aurora Viewer on macOS

Vega's Home Manager profile includes `aurora-viewer`. The package builds the
viewer from source and provides `Aurora Viewer.app` and the `aurora-viewer`
command. Applying Vega's configuration makes the app available in
`~/Applications/Home Manager Apps/`.

Build it without activating the configuration:

```sh
nix build path:.#aurora-viewer
./result/bin/aurora-viewer --version
```

Run the offline demo:

```sh
AURORA_DEMO=1 ./result/bin/aurora-viewer --title "Test macos"
```

The demo uses separate settings and caches and needs no Second Life account.
For normal use, launch the app from Finder or run `aurora-viewer` after applying
the configuration. Log in manually.

## Control bridge

Upstream Aurora has no automation API, so forge patches one in
([`control.patch`](../.tack/patches/aurora-viewer/control.patch)). It lets agents
read chat and conversations, reply to IMs and drive the viewer when its own
window is no use, for example while the scene draws black. With
`AURORA_CONTROL_DIR` unset, the viewer behaves exactly as upstream.

Launch the app with the bridge on Vega:

```sh
aurora-viewer-control
```

The launcher opens a new instance of the Home Manager app with
`AURORA_CONTROL_DIR=~/Library/Caches/aurora-control` and passes its arguments
to the viewer. If a viewer with the bridge already answers there, it refuses;
if a viewer that did not quit cleanly left the directory behind, it removes the
stale socket and directory first. Launches from Finder and `aurora-viewer` stay
without the bridge: the endpoint is opt-in per session, so no agent can drive a
session a person did not start for that. A person still logs in by hand; the
bridge never handles credentials.

How it works:

- The viewer creates the directory itself (mode 0700; an existing path is
  refused) and listens on `control.sock` (0600). Connections from other users
  are refused. Quitting removes both.
- Each connection carries one JSON request per line and gets one reply line:
  `result` or `error`, plus `request_id`.
- Connection threads only forward requests. The frame answers them through the
  viewer's own paths: chat and IMs go through the conversation field's handler,
  inventory edits through the inventory window's, notifications through the
  cards' answers, shortcuts through the key handler. Every network command
  passes `App::send`, so RLVa's send boundary and the simulator's permissions
  apply. Protected inventory, worn items, no-copy rules and RLVa restrictions
  (`@showinv`, `@viewscript`, `@shownearby`, `@showloc`, camera locks) refuse
  the matching tools. Login, account, proxy, update and RLVa preferences are
  out of reach of `viewer_settings`.
- Receipts keep the last 128 commands and an event ring the last 512 entries
  (chat and IM lines, notifications, screen, region, posture, commands).
- Automation movement holds and drags end 10 seconds after their last renewal.
- With requests waiting and no frame for 250 ms (macOS stops redrawing an
  occluded window), the bridge runs a frame itself.

The client, CLI and MCP server are the `aurora-control` package
([`tools/aurora-control`](../tools/aurora-control)), standard-library Python.
`aurora-control --directory DIR TOOL` reads JSON arguments on stdin;
`aurora-control-mcp --directory DIR` serves the sixteen tools and the
`aurora://guide` and `aurora://tools` resources over stdio. Codex has the
`aurora` server behind tool search; Claude attaches it on request:

```sh
claude --mcp-config ~/.claude/mcp-available/aurora.json
```

The [`aurora-viewer-control` skill](../modules/development/ai-skills/skills/aurora-viewer-control/SKILL.md)
describes the workflows and safety rules.

Not covered yet: rezzing new prims, notecards, teleports, payments and
purchases. Use the visual fallback (`viewer_capture`, `viewer_input`) or the
viewer itself.

### Checks

- The patch's Rust tests (`control::tests`, `app::control_bridge`) run in the
  package build: request framing, receipt and event limits, leases, settings
  pointers and type checks, the endpoint's permissions and cleanup, and a
  settings round trip on the real preferences.
- `checks.aarch64-darwin.aurora-control` runs the client, CLI and MCP framing
  tests against a stand-in socket.
- `e2e_demo.py` drives an offline demo end to end; it refuses to run unless
  `viewer_state` reports `demo=true`. macOS draws nothing for a covered
  window, so the capture step reports a skip while the viewer is covered.
  `AURORA_DEMO=1 aurora-viewer-control` starts the demo with the bridge too:

```sh
AURORA_DEMO=1 AURORA_CONTROL_DIR=/tmp/aurora-e2e ./result/bin/aurora-viewer &
python3 "$(nix build --no-link --print-out-paths path:.#aurora-control)/lib/aurora-control/e2e_demo.py" /tmp/aurora-e2e
```

## Port and package

The source is currently pinned to upstream `main` (`2b41d6f6`, past `v0.9.14`)
through the `aurora-viewer` tack pin; the package takes its revision and date
from `.tack/pins.lock.json` via `packages/tack-pin.nix`. Tack applies the
source patches in `.tack/patches/aurora-viewer/` to the pin, so an update stops
on a patch that no longer applies. The three `wgpu` patches stay in the
package: they patch vendored `Aurora-Viewer/wgpu` crates, not the pinned viewer
source.

Upstream `main` past `v0.9.14` includes the macOS browser integration,
media-pack selection, binding-array page-limit fixes, world render scaling,
masked-pixel rejection, lean folded scene shaders on M4/M5 (`#5549`, `#6256`,
which also fix the Apple Metal compiler encode failure `#4785` and supersede
the former `metal-outlined-debug-view.patch`, `wgpu-hal-outlined-functions.patch`,
and `metal-shader-cost.patch`), Apple MetalFX Temporal Scaler (`#5856`, `#5988`),
2× faster FSR and display upscaling on M5 (`#6140`, `#6141`), 4K ray-traced GI /
lights / shadows optimizations (`#5689`, `#6293`), the pass-by-pass Metal GPU
timer (`#5532`), and macOS Resource Monitor CPU/memory/thread metrics (`#5535`).
The former `journal-texture-staging.patch` was dropped at `0.9.14`, and
`metal-outlined-debug-view.patch`, `wgpu-hal-outlined-functions.patch`, and
`metal-shader-cost.patch` were dropped with this `main` pin.

Two tack patches remain on the viewer source:

- `control.patch` adds the local control bridge described above.
- `m5-hardware-perf.patch` tunes CPU scheduling, staging memory, TBDR
  attachments, rendering passes, and shaders for Apple Silicon (local
  Aurora-Viewer branch `perf/m5-hardware-perf`, not yet submitted upstream;
  remove once upstream includes it). It sets `QOS_CLASS_USER_INTERACTIVE` on
  frame and encoder-finisher threads and `QOS_CLASS_UTILITY` on background
  decode pools, caps frame-parallel helpers to free performance cores
  (`hw.perflevel0.physicalcpu - 2`), sizes the staging pool for unified-memory
  Macs (`8 × 32 MB` at ≥8 GB GPU working set, `2 × 32 MB` at 4–8 GB) so 2048²
  mip chains stage off the main thread, marks single-pass cleared-and-discarded
  targets `TRANSIENT_ATTACHMENT` so Metal keeps them `MTLStorageMode::Memoryless`,
  adds bit-exact AArch64 NEON paths for box mipmaps and BC7 validation, requests
  `Features::SUBGROUP` for single-barrier 256-workgroup parallel auto-exposure
  and ocean FFT radix-2 reductions, packs `cs_blend_irradiance` into 64-wide
  workgroups for 100% simdgroup occupancy, replaces small dynamically indexed
  `var` local arrays in `common.wgsl`, `post.wgsl`, `taa.wgsl`,
  `contact_shadows.wgsl`, `rt_gi.wgsl`, and `rt_lights.wgsl` with scalar locals
  so Apple GPUs do not spill to thread-private memory, folds sorted blend
  pipelines and prunes solid-only/studio/RT-CSM paths in folded scene shaders,
  skips unused display-depth and MetalFX/DLSS alpha upscaling passes, lowers
  steady-state probe refresh from 60 to 12 faces/s, throttles idle hover-pick
  readbacks, eliminates the post sRGB roundtrip, fast-paths sharp RT sun
  shadows (`cs_trace_sharp`, skipping temporal reuse/SVGF denoise/filter when
  `rt_sun_softness == 0` and `ray_tracing.lights` is off), specializes sun-only
  RT reuse without local-light ReSTIR registers, and removes redundant `hit_of`
  and `surface_at` work from RT shadow/glass candidates.

Three package patches (`wgpu-hal-metal-perf.patch`, `wgpu-core-metal-perf.patch`,
and `wgpu-metal-perf.patch`, from local `Aurora-Viewer/wgpu` branch
`perf/metal-apple-silicon`, not yet submitted upstream) patch the vendored
`Aurora-Viewer/wgpu` crates on macOS:

- Batch bindless `useResources:count:usage:stages:` and
  `MTLResidencySet::addAllocations:count:` calls instead of per-texture ObjC
  message sends.
- Implement `Features::PIPELINE_CACHE` on Metal via `MTLBinaryArchive` with
  `RwLock` lookup/mutation synchronization and retained backing file (plus
  `wgpu::util::pipeline_cache_key` support for `Backend::Metal`) so Aurora's
  disk pipeline cache works on macOS.

Preferences › Graphics › Smoothness includes a 50–100% 3D render scale, and
Preferences › Graphics › Anti-aliasing includes Apple MetalFX temporal
upscaling on macOS. The interface and HUDs stay at native resolution, and saved
photos bypass scaling. `AURORA_RENDER_SCALE` and `AURORA_TEXTURE_BUDGET_MB`
allow isolated comparisons.

Vega's `mutablePreferences` ([`modules/desktop/aurora-viewer/default.nix`](../modules/desktop/aurora-viewer/default.nix))
layers M5 Pro performance overrides onto the exported `settings.json` and
`demo-settings.json` dumps: Apple MetalFX temporal upscaling (Balanced 1.7× for
live, Quality 1.5× for demo) with `sharpen = 0.0` (avoiding the 0.65 ms/f Retina
CAS pass), hardware ray-traced 512 m sun shadows (`ray_tracing.enabled = true`,
`rt_sun_softness = 0.0`, `rt_quality = 0`, `shadows = true`, `shadow_quality =
1`, `contact_shadows = false`), standard sorted blending (`blend_order = 0`),
half-res GTAO Low (`gtao_quality = 0`), RT local lights/indirect/reflections
and SSR/mirrors/planar reflections off, explicit 10 GB manual texture budget
(avoiding macOS's 2 GB `auto_texture_budget` fallback), 20 GB disk cache,
`vsync = false` (`PresentMode::Immediate`), 120 FPS ProMotion cap, 300k
non-friend avatar complexity cap (`max_avatars = 12`, keeping friends
unthrottled), and continuous 60 FPS autotune (`min_draw_distance = 64 m`) on
the live profile.

The package builds upstream's release profile with fat LTO and 16 codegen units
in place of thin LTO; the tests run in the dev profile. It identifies itself
as the pin's version plus the commit, for example
`0.9.14-unstable-2026-12-11+macos.2b41d6f6`. The app bundle includes an icon
and microphone usage description. Earlier performance measurements below
describe the October build; they have not been repeated for this source revision.

## Measured on Apple M5 Pro

On the `2b41d6f6` + `m5-hardware-perf` + `wgpu-metal-perf` build (3456×2104
Retina output, MetalFX Balanced 2032×1237 internal, half-res GTAO Low, 32
probes, 20-avatar offline demo, Metal System Trace after shader folding):

- **Shadows off, `sharpen = 0.0`**: 119.7 FPS (`6.28 ms/f` Aurora GPU busy,
  3.2 spill events/f up to 144 B); `sharpen = 0.25` adds `0.65 ms/f` in `post`.
- **Hardware RT 512 m sharp sun shadows (`ray_tracing.enabled = true`,
  `rt_sun_softness = 0.0`, `shadow_quality = 1`, `contact_shadows = false`)**:
  100.9 FPS (`8.38 ms/f` Aurora GPU busy; up from 66.3 FPS / `12.66 ms/f`
  before the sharp-sun direct fast path and `cs_trace_sharp`).
- **2048 px CSM + contact shadows (`shadow_quality = 2`, `contact_shadows =
  true`)**: 100.1 FPS (`8.73 ms/f` Aurora GPU busy, zero contact-shadow spills).
- **Hardware RT 512 m soft sun shadows (`rt_sun_softness = 0.5`,
  `lights = false`)**: 67.3 FPS (`12.42 ms/f` Aurora GPU busy).
- **Hardware RT sun + local lights (`lights = true`)**: 42.7 FPS
  (`22.23 ms/f` Aurora GPU busy).

Earlier October measurements below remain for historical context:

The packaged offline High demo at 3456×2112 output reached median 35.7 FPS at
100% world scale, 73.8 FPS at 67%, and 114.2 FPS at 50%. Each run completed
1,800 frames in a visible window; medians use the final 15 profile samples.
A denser 9,000-texture/20-avatar stress scene reached 30.0/40.0/43.9 FPS at
those scales, with CPU draw submission becoming a limit. These are offline
measurements, not a promise of live-region performance. Saved 1920×1080 photos
were checked at 50% world scale and rendered at the requested resolution.

A stationary live-view Metal System Trace showed the GPU active for about 91%
of a 10.54-second trace, with median 18.74 ms active per frame. Fragment shading
was the main cost; spatial upscaling took about 0.77 ms and egui 0.23 ms.
These pipeline timings overlap. More texture budget is unlikely to help that
view: about 4.2 GB was resident within the manually selected 10 GB budget.
The dropped early-alpha patch measured 145.6 before / 146.5 FPS after in a separate
layered-hair offline scene (3,000 frames, final 15 profile samples); that small
difference does not establish an FPS improvement in the live scene. A later
live trace measured 21.05 ms GPU active per frame, with vertex work higher too
(8.28 vs 7.19 ms); the changing live workload prevents attributing that
difference to the alpha change.

The 8 November package passed 7,920 workspace tests (52 ignored), including
the rebased GPU alpha tests and the separately executed statistics HTTP fixture.
The Nix package build and application version check also passed. These checks
ran without activating Vega's configuration.

## Limits

This packages upstream's macOS port of an early-development viewer. Grid login,
voice, teleporting and prolonged sessions need manual validation. Tests and
the offline demo do not establish live-grid compatibility.

CEF/video media plugins are not bundled. Upstream handles macOS media packs; this package does not bundle one.
The package does not configure system-wide Second Life URL-scheme registration.

Updates remain declarative: advance the pinned source and Cargo hashes,
refresh the patch, rebuild and validate the demo before applying the new
configuration.
