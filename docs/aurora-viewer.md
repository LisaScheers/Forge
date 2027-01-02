# Aurora Viewer on macOS

Vega's Home Manager profile includes `aurora-viewer`. The package builds the
viewer from source and provides `Aurora Viewer.app` and the `aurora-viewer`
command. Applying Vega's configuration makes the app available in
`~/Applications/Home Manager Apps/`.

The Vega system job reuses the final viewer from GitHub Actions until
[Attic is enabled](attic.md#github-actions). Any change to the Nix output
path, including a change to the patched source, starts a new cache entry.
Once Atlas is ready, [seed the cache from Vega](attic.md#seed-aurora-from-vega)
to avoid a cold CI build.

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

The source is currently pinned to upstream `main` (`d4d4db1c5`, past `v0.9.14`)
through the `aurora-viewer` tack pin; the package takes its revision and date
from `.tack/pins.lock.json` via `packages/tack-pin.nix`. Tack applies the
source patches in `.tack/patches/aurora-viewer/` to the pin, so an update stops
on a patch that no longer applies. The three `wgpu` patches stay in the
package: they patch vendored `Aurora-Viewer/wgpu` crates, not the pinned viewer
source.

Upstream `main` past `v0.9.14` includes the macOS browser integration,
media-pack selection, binding-array page-limit fixes, world render scaling,
masked-pixel rejection, lean folded scene shaders on M4/M5 (`#5549`, `#6256`,
`#6451` — including `FOLD_AVATAR_DRY` and folded sorted blend pipelines, which
supersede our earlier avatar wet/snow gating and `blend_depth` fold slots as
well as the former `metal-outlined-debug-view.patch`,
`wgpu-hal-outlined-functions.patch`, and `metal-shader-cost.patch`), Apple
MetalFX Temporal Scaler (`#5856`, `#5988`) and Frame Interpolation (`#6360` —
wired to `metalfx_fg` via stock `wgpu`'s `as_hal_mut`, superseding our local
`metalfx2` / `push_hal_command` wrapper; plus drawn-cap pacing `#6874` and
flicker-free frame-gen nameplates `#6953`, `#7033`), 2× faster FSR and display
upscaling on M5 (`#6140`, `#6141`), Apple GPU GTAO upsample (`#6282`), M5 Pro
RT GPU timer fixes (`#6359`), compute shader modules without loop bounding
(`#6361`), reflection probe `REFRESH_CAPTURES_PER_SEC` pacing (`#6383`,
superseding our local `scene/probes.rs` cadence patch), hybrid P-core
reservation (`#6463`), 4K ray-traced GI / lights / shadows optimizations
(`#5689`, `#6293`, `#6485`), adaptive texture and mesh loading (`#6812`),
mesh-body skin RT/GTAO artifact fixes (`#6887`), superseded pipeline build
cancellation (`#6983`), configurable concurrent download limits (`#6998`),
non-blocking photo shader waits (`#7029`), Quasar Mesh Processing and default
distant mesh lightening (`#7043`, `#7059`), shadow-plane ledge shadows
(`#7044`), the pass-by-pass Metal GPU timer (`#5532`), and macOS Resource
Monitor CPU/memory/thread metrics (`#5535`).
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
  so Apple GPUs do not spill to thread-private memory, prunes solid-only,
  studio, and RT-CSM paths in folded scene shaders, skips unused display-depth
  and MetalFX/DLSS alpha upscaling passes, throttles GPU hover-pick readbacks
  (250 ms moving / 750 ms stationary on posed or jittered targets / 1 s
  stationary static, keeping clicks immediate), eliminates the post sRGB
  roundtrip, fast-paths sharp RT sun shadows (`cs_trace_sharp`, skipping
  temporal reuse/SVGF denoise/filter when `rt_sun_softness == 0` and
  `ray_tracing.lights` is off), traces Low-quality (`rt_quality = 0` /
  `LampQuality::LOW`) sharp RT sun shadows at half resolution without glass
  transmittance (`cs_trace_sharp_half` + `sun_ray_sharp_solid`, with
  `SOLID`-only `scene_tlas` mask and 2-frame checkerboard temporal reuse via
  zero-spill `cs_reproject_sharp_half` + indirect `cs_trace_sharp_misses`,
  toggleable via `AURORA_RT_CHECKER=0`) followed by an `f16` edge-aware
  depth/normal bilateral upsample (`rt_shadows_upsample.wgsl`, uniform-block
  fast path; Medium/High and offline photos keep 1:1 full-res), clamps RT sun
  ray reach from draw distance (`(far * 1.25).clamp(128, 512)`), paces and
  staggers already-built skeleton BLAS rebuilds at Low RT quality
  (distance-tiered drift caps, max 3 paced skeletons/frame for moderate drift
  ≤8 cm, immediate rebuild on unbuilt or fast motion), skips separate
  translucent-layer receiver/trace passes (`rt_layer_direct`) and collapses
  the 3-pass `occlusion depth` sequence into 1 pass + blit at Low RT quality
  without screen-space contact/soft shadows, eliminates 304-byte `DrawRecord`
  stack value copies across `object.wgsl` fragment paths and folds unused
  projector, rez, and portal branches in `frame.light_mode.w`
  (`NO_PROJECTORS`/`NO_REZ`/`NO_PORTAL` via O(1) `RecordStore` refcounts),
  deduplicates `sample_probes_pair` across `shade_pbr` and `legacy_light` on
  EEP skies, deduplicates `shadow_factor`/`cascade_shadow` call sites
  and gates traced-layer state for `shader_prune`, specializes sun-only RT
  reuse without local-light ReSTIR registers, adds alpha-only/glass-only ray
  candidate helpers (`base_alpha`, `glass_base_color`, `strand_stops_alpha`,
  non-curved `shadows_at` fast path), early-outs solidly back-facing smooth
  normals in `rt_shadows.wgsl`, trims Low GTAO (`quality(0)` XeGTAO 1×2
  slices/steps, 1 bent-normal blur pass, and 2×2-block half-res upsample
  without local arrays), requests `Features::SHADER_F16` and adds native `f16`
  shader variants for `gtao.wgsl`, `rt_denoise.wgsl`, `glow.wgsl`, and
  `post.wgsl`/`sun_shafts.rs`, caches/skips redundant 3-cascade fallback CSM
  draws while RT shadows are active (30-frame / 4 m cadence at Low RT quality,
  preserving projector spots via `LoadOp::Load` + `shadow_tile_clear`), and
  skips redundant `ao_depth` blended prepasses when AO/contact/RT/soft are all
  off. All 7 visual/behavioral knobs (`rt_half_res_shadows`, `rt_checkerboard`,
  `rt_translucent_shadows`, `rt_skeleton_pacing`, `rt_csm_cache`, `shader_f16`,
  and `hover_pick_throttle`) are exposed as live-switchable toggles in
  Preferences › Graphics (Ray tracing and Smoothness › Hardware optimizations),
  with `AURORA_RT_CHECKER=0|1` still available as a launch override.

Three package patches (`wgpu-hal-metal-perf.patch`, `wgpu-core-metal-perf.patch`,
and `wgpu-metal-perf.patch`, from local `Aurora-Viewer/wgpu` branch
`perf/metal-apple-silicon`, not yet submitted upstream) patch the vendored
`Aurora-Viewer/wgpu` crates on macOS:

- Batch bindless `useResources:count:usage:stages:` and
  `MTLResidencySet::addAllocations:count:` calls instead of per-texture ObjC
  message sends.
- Implement `Features::PIPELINE_CACHE` on Metal via immutable multi-segment
  `MTLBinaryArchive` (`WGPUMBA1`) bundles with `RwLock` lookup/mutation
  synchronization (plus `wgpu::util::pipeline_cache_key` support for
  `Backend::Metal`), avoiding the Apple `gpuarchiver` repack error on
  incrementally folded fragment shaders (`pipeline no. '211'`).
  (Note: Metal `AGXMetalG17X` rejects `supportIndirectCommandBuffers = YES` on
  fragment shaders with direct `[[texture(n)]]`/`[[sampler(n)]]` bindings, so
  Metal ICB GPU culling awaits upstream `naga`/`wgpu-hal` full bind-group
  argument buffers; Aurora's CPU culling + GPU Hi-Z occlusion already takes
  `< 1 ms` CPU on 21k-object plots.)

Preferences › Graphics › Smoothness includes a 50–100% 3D render scale, and
Preferences › Graphics › Anti-aliasing includes Apple MetalFX temporal
upscaling on macOS. The interface and HUDs stay at native resolution, and saved
photos bypass scaling. `AURORA_RENDER_SCALE` and `AURORA_TEXTURE_BUDGET_MB`
allow isolated comparisons.

Vega's `mutablePreferences` ([`modules/desktop/aurora-viewer/vega.nix`](../modules/desktop/aurora-viewer/vega.nix))
layers M5 Pro performance overrides onto the exported `settings.json` and
`demo-settings.json` dumps: Apple MetalFX temporal upscaling (Balanced 1.7× for
live, Quality 1.5× for demo) with `sharpen = 0.0` (avoiding the 0.65 ms/f Retina
CAS pass) and `metalfx_reactive = false`, macOS 26+ Apple MetalFX Frame
Interpolation (`metalfx_fg = true` on the live profile; pass `AURORA_METALFX_FG=0`
to disable per session), hardware ray-traced 512 m sun shadows
(`ray_tracing.enabled = true`, `rt_sun_softness = 0.0`, `rt_quality = 0`,
`rt_half_res_shadows = true`, `rt_checkerboard = true`,
`rt_translucent_shadows = false`, `rt_skeleton_pacing = true`,
`rt_csm_cache = true`, `shader_f16 = true`, `hover_pick_throttle = true`,
`shadows = true`, `shadow_quality = 1`, `contact_shadows = false`), Quasar
distant mesh lightening (`lod_lighten = true`), standard
sorted blending (`blend_order = 0`), half-res GTAO Low (`gtao_quality = 0`),
RT local lights/indirect/reflections, SSR/mirrors/planar reflections,
DoF/motion blur, far terrain/objects, and overlays off, explicit 10 GB manual
texture budget (avoiding macOS's 2 GB `auto_texture_budget` fallback), 20 GB
disk cache, `vsync = false` (`PresentMode::Immediate`), 120 FPS ProMotion cap,
32 local lights (`others_attached_lights = false`), `avatar_physics_detail = 0.5`,
300k non-friend avatar complexity cap (`max_avatars = 12`, keeping friends
unthrottled), and autotune disabled.

The package builds upstream's release profile with fat LTO and 16 codegen units
in place of thin LTO; the tests run in the dev profile. It identifies itself
as the pin's version plus the commit, for example
`0.9.14-unstable-2026-12-23+macos.d4d4db1c`. The app bundle includes an icon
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

Follow-up warm-cache A/B Metal System Trace on Apple M5 Pro (Round 3 vs Round 2,
same 3456×2104 Retina MetalFX Balanced 20-avatar demo):

- **RT sharp sun (`rt_q1_sharp`)**: `rt shadows` −31.1% (`2.19 → 1.51 ms`,
  spills `160 B → 144 B`; `1.30 ms` at boost clock), `gtao` (`f16`) −28.9%
  (`2.01 → 1.43 ms`), fallback CSM `shadow` −82.6% (`0.23 → 0.04 ms`,
  `3.01 → 0.50` calls/f), `shadow merge: extract` −100%, `glow` (`f16`) −11.8%.
- **RT soft sun (`rt_q1_soft`)**: `rt shadows` −31.3% (`2.27 → 1.56 ms`),
  `gtao` (`f16`) −33.5% (`1.85 → 1.23 ms`), `rt lights denoise` (`f16`) −5.7%
  (`1.40 → 1.32 ms`), total GPU busy `12.58 → 11.49 ms/f`.
- **Pipeline cache (`WGPUMBA1`)**: zero `gpuarchiver` repack errors on t=15s
  folded shaders (`52.6 MB` saved cleanly; warm reload `207 ms from the pipeline
  cache`).
- **macOS 26+ MetalFX Frame Interpolation (`AURORA_METALFX_FG=1`)**: hardware
  `MTLFXFrameInterpolator` (UBFNet fused-MXU) runs cleanly under
  `MTL_DEBUG_LAYER=1` at locked `60.0 real + 60.0 generated = 120.0 FPS`
  (`8.43 / 8.24 ms` pacing, `sd 0.20 ms`, `~5.2 ms` GPU at full 3456×2104).
- **Round 4 live-scene GPU pass reductions (same 3456×2104 Retina MetalFX
  Balanced 20-avatar demo, `rt_q1_sharp` at `rt_quality = 0`)**: **92.5 real
  FPS** (`6.86 ms/f` Aurora GPU busy, faster than `csm_q2` at `8.92 ms/f`),
  with `rt shadows` (`cs_trace_sharp_half`) at `0.38 ms` (`48 B` spill, down
  from `1.31 ms / 144 B`) + `rt shadows upsample` (`f16` uniform-block
  bilateral) at `0.19 ms` (`0 B` spill) = `0.57 ms` total (−56.5%),
  `translucent lighting receivers` and `rt translucent direct light` eliminated,
  `occlusion depth` collapsed from 3 passes to 1 pass + blit, and `frame`
  skeleton BLAS rebuild spill events cut `14.1 → 9.1–10.1/f`.
- **Round 5 real-FPS optimizations (same 3456×2112 Retina MetalFX Balanced
  20-avatar demo, warm pipeline cache, `MTL_DEBUG_LAYER=1` clean)**:
  **95.4 real FPS** (`6.41 ms/f` Aurora GPU busy; **96.7 FPS** / `6.42 ms/f`
  with `AURORA_RT_CHECKER=0` in the lightweight demo). Folded `scene b`
  (`fs_blend`) register spills eliminated completely (`320 B → 0 B`, `0.19 →
  0.13 ms`), `scene a` spills cut 80% (`80 B → 16 B`, `1.64 → 1.45 ms`), Low
  `gtao` cut nearly in half (`1.24 → 0.66 ms` in `rt_q1_sharp`, `1.70 →
  0.79 ms` in `rt_q1_soft`), `rt shadows` checkerboard temporal reuse adds a
  `0 B`-spill reprojection pass (`0.14 ms`) + indirect miss trace (`0.30 ms`) +
  faster upsample (`0.11 ms`, `0.55 ms` total vs `0.57 ms` in demo while
  halving BVH traversal in dense live regions), and Low-RT fallback CSM draws
  drop from `0.50` to `0.03` calls/f (`< 0.01 ms/f`).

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
