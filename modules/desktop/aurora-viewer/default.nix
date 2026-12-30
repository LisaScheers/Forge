{
  config,
  inputs,
  lib,
  ...
}: let
  # Apple M5 Pro (Vega: 3456x2112 Retina @ 120 Hz ProMotion, 37.44 GB GPU
  # working set, Metal via wgpu) graphics and performance overrides layered
  # over the exported settings dumps.
  m5Common = {
    # Match upstream d4d4db1c5 (SETTINGS_VERSION = 57) so activation does not
    # downgrade the live file back to v28 and re-trigger v29-v57 migrations
    # (which would overwrite blend_order, render_scale_auto, and camera limits).
    settings_version = 57;
    bar_scale = 1.0;

    # Apple MetalFX Temporal Scaler (antialiasing = 7 + metalfx = true) is ~3x
    # faster than WGSL FSR 3.1 on Apple Silicon and stays crisp at Retina
    # without CAS (sharpen = 0.0 saves 0.65 ms/f at 3456x2112). Keep the
    # experimental reactive mask off (~0.3 ms/f saved).
    antialiasing = 7;
    metalfx = true;
    metalfx_fg = false;
    metalfx_reactive = false;
    fsr_fg = false;
    dlss = false;
    allow_overlays = false;
    sharpen = 0.0;
    specular_aa = true;
    hdr_emissive = true;

    # Inactive while MetalFX (antialiasing = 7) sets the internal resolution;
    # keeps 1x logical Retina (50%) as a clean fallback if AA is switched.
    render_scale_auto = false;
    render_scale_percent = 50;

    # Metal lacks SHADER_EARLY_DEPTH_TEST, so exact OIT cannot run; keep
    # standard sorted blending explicitly instead of stochastic OIT.
    blend_order = 0;

    # Hardware ray-traced 512 m sun shadows (plus colored glass and translucent
    # hair/cloth RT sun shadows) with sharp single-ray output (rt_sun_softness =
    # 0.0) so rt_shadows.wgsl writes directly to the final mask and skips the
    # temporal reuse/SVGF denoise/filter passes (-4.0 ms/f on M5 Pro). Keep RT
    # local lights, indirect, and reflections off on Metal (upstream notes Metal
    # RT indirect/reflections are not ready yet).
    ray_tracing = {
      enabled = true;
      lights = false;
      indirect = false;
      reflections = false;
    };
    rt_sun_softness = 0.0;
    rt_quality = 0;
    rt_half_res_shadows = true;
    rt_checkerboard = true;
    rt_translucent_shadows = false;
    rt_skeleton_pacing = true;
    rt_csm_cache = true;
    shader_f16 = true;
    hover_pick_throttle = true;
    mirrors = 0;
    ssr = false;
    normal_precision = 0;
    projector_shadows = false;
    soft_shadows = false;
    bloom = false;
    dof.enabled = false;
    motion_blur.enabled = false;
    screen_indirect_light = false;
    volumetric_clouds = false;
    sun_rays = false;
    far_terrain = false;
    far_objects = false;
    water_effects.enabled = false;

    # Scene, culling, and streaming tuned for unified memory and NVMe SSD.
    occlusion_culling = true;
    lod_factor = 2.0;
    tree_lod_factor = 0.5;
    smooth_lod = true;
    object_fade = true;
    lod_repair = false;
    # Follow upstream #7043/#7059 (Quasar Mesh Processing): lighten dense
    # distant meshes by default while keeping original detail close up.
    lod_lighten = true;
    avatar_cache = true;
    probe_range = 128.0;

    # Keep manual texture budget: on macOS vram::heap_sizes_mb returns None, so
    # auto_texture_budget falls back to 2048 MB despite the 37.44 GB working set.
    texture_budget_auto = false;
    texture_budget_mb = 10000;
    max_texture_resolution = 2048;
    anisotropy = 8;
    cache_size_mb = 20480;
    bandwidth_kbps = 3000;
    download_connections = "Automatic";

    # On Metal, vsync = false selects PresentMode::Immediate (displaySyncEnabled
    # = false), avoiding FIFO 60->30 FPS cliffs while WindowServer still prevents
    # tearing.
    vsync = false;
    fps_cap = true;
    background_fps_cap = true;
    background_fps_limit = 15;
    background_gpu_pause = true;
    autotune = {
      continuous = false;
      keep_continuous = false;
    };
  };

  # Live grid profile: target 60+ FPS in dense 20k+ object regions on Retina.
  m5Live = lib.recursiveUpdate m5Common {
    # MetalFX Balanced (1.7x -> ~2033x1242 internal -> 3456x2112 output):
    # 38% more shaded pixels than 50% logical scale, 65% fewer than native 2x.
    # Enable upstream macOS 26+ Apple MetalFX Frame Interpolation (#6360,
    # metalfx_fg = true) to double displayed FPS up to Vega's 120 Hz ProMotion
    # ceiling; pass AURORA_METALFX_FG=0 to disable for a single session.
    fsr_quality = 2;
    metalfx_fg = true;

    # Hardware ray-traced 512 m sun shadows (ray_tracing.enabled = true,
    # rt_sun_softness = 0.0) with lightweight 1024 px fallback CSM for probes
    # and deep blended layers (shadow_quality = 1). Faster on M5 Pro than
    # 2048 px CSM + contact shadows, with pixel-accurate contact occlusion so
    # screen-space contact shadows stay off (-2.3 ms/f). Half-res GTAO Low adds
    # ambient contact depth.
    shadows = true;
    shadow_quality = 1;
    contact_shadows = false;
    ssao = 1;
    ao_method = 1;
    gtao_quality = 0;
    water_reflections = 0;
    reflection_probes = 2;
    probe_count = 32;

    # Cap non-friend avatar complexity (was unlimited), distant avatar physics,
    # and crowd/facelight shading cost while keeping complexity_mode = 1
    # ("Except friends") from settings.json.
    draw_distance = 128.0;
    draw_distance_stepping = true;
    max_avatars = 12;
    max_complexity = 300000;
    max_particles = 2048;
    local_light_count = 32;
    others_attached_lights = false;
    avatar_physics_detail = 0.5;

    # Match Vega's 120 Hz ProMotion ceiling (autotune stays off via m5Common).
    fps_limit = 120;
  };

  # Offline demo profile: hardware RT sun shadows with MetalFX Quality
  # (~67% internal scale) and deterministic uncapped benchmarking.
  m5Demo = lib.recursiveUpdate m5Common {
    fsr_quality = 1;
    shadows = true;
    shadow_quality = 1;
    contact_shadows = false;
    fps_limit = 500;
  };
in {
  overlays.aurora-viewer = final: _prev: {
    aurora-viewer = final.callPackage ../../../packages/aurora-viewer/package.nix {source = inputs.aurora-viewer;};
  };
  perSystem = {pkgs, ...}:
    lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      packages.aurora-viewer = pkgs.aurora-viewer;
    };

  # No binary cache has it: Vega compiles it (with its tests) whenever the
  # source or its Nixpkgs inputs change.
  den.aspects.aurora-viewer.homeManager = {pkgs, ...}: {
    home.packages = [pkgs.aurora-viewer];
  };
  den.aspects."lisa@vega".includes = [config.den.aspects.aurora-viewer];

  # Exported from Aurora's settings UI with Vega M5 Pro performance overrides;
  # the viewer may rewrite these files.
  den.aspects."lisa@vega".homeManager.forge.mutablePreferences = {
    "Library/Application Support/org.Aurora.AuroraViewer/settings.json".settings =
      lib.recursiveUpdate (lib.importJSON ./settings.json) m5Live;
    "Library/Application Support/org.Aurora.AuroraViewer/demo/settings.json".settings =
      lib.recursiveUpdate (lib.importJSON ./demo-settings.json) m5Demo;
  };
}
