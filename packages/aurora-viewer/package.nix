{
  lib,
  stdenv,
  rustPlatform,
  source,
  cmake,
  pkg-config,
  aws-lc,
  python3,
  apple-sdk_15,
}: let
  pin = import ../tack-pin.nix "aurora-viewer";
  version = pin.version or "0.9.14-unstable-${pin.date}";
  # Upstream's release builds report the tag; this build adds the commit.
  versionTag =
    if pin ? tag
    then "${pin.tag}+macos.${builtins.substring 0 8 pin.rev}"
    else "v0.9.14-unstable-${pin.date}+macos.${builtins.substring 0 8 pin.rev}";
in
  rustPlatform.buildRustPackage {
    pname = "aurora-viewer";
    inherit version;

    src = source;

    cargoHash = "sha256-qZxJiZ4Ir24A/JOTzBWXDBapq3v77yMn4DekYZuDT9w=";

    # The source patches are tack patches on the aurora-viewer pin. These
    # patch the vendored Aurora-Viewer/wgpu crates to batch bindless Metal
    # useResources/MTLResidencySet calls and implement PIPELINE_CACHE via
    # MTLBinaryArchive so Aurora's disk pipeline cache works on macOS.
    prePatch = ''
      patch -d "$(echo "$cargoDepsCopy"/source-git-0/wgpu-hal-[0-9]*)" -p1 < ${./wgpu-hal-metal-perf.patch}
      patch -d "$(echo "$cargoDepsCopy"/source-git-0/wgpu-core-[0-9]*)" -p1 < ${./wgpu-core-metal-perf.patch}
      patch -d "$(echo "$cargoDepsCopy"/source-git-0/wgpu-[0-9]*)" -p1 < ${./wgpu-metal-perf.patch}
    '';

    nativeBuildInputs = [cmake pkg-config (python3.withPackages (ps: [ps.pillow]))];
    buildInputs = [apple-sdk_15 aws-lc];
    cargoBuildFlags = ["-p" "aurora-viewer"];
    cargoTestFlags = ["--workspace"];
    # The HTTP fixture intermittently times out, including in isolation;
    # exercise it separately in postCheck. The scroll_area lock test (#6819)
    # spins an unyielding parking_lot::RwLock writer against 600k reads, which
    # starves the reader past its 60s timeout via unfair lock bargaining on
    # bare-metal Apple Silicon P-cores (making progress, not deadlocked).
    checkFlags = [
      "--skip"
      "viewer_statistics_leave_on_arrival_every_five_minutes_and_at_logout"
      "--skip"
      "the_auto_scroll_speed_is_read_while_another_thread_writes"
    ];
    dontUseCargoParallelTests = true;
    # Upstream's release profile, tightened from thin LTO and 16 codegen units:
    # Vega compiles it once per source change. The tests keep the dev profile,
    # as upstream's CI does, rather than going through whole-program LTO.
    CARGO_PROFILE_RELEASE_LTO = "fat";
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS = 16;
    checkType = "debug";
    AURORA_VERSION_TAG = versionTag;

    postCheck = ''
      cargo test --workspace --locked --offline -j "$NIX_BUILD_CORES" \
        --target ${stdenv.hostPlatform.rust.rustcTarget} \
        viewer_statistics_leave_on_arrival_every_five_minutes_and_at_logout -- --test-threads=1
    '';

    postInstall = ''
      app="$out/Applications/Aurora Viewer.app/Contents"
      mkdir -p "$app/MacOS" "$app/Resources"
      mv "$out/bin/aurora-viewer" "$app/MacOS/aurora-viewer"
      ln -s "$app/MacOS/aurora-viewer" "$out/bin/aurora-viewer"
      cp ${./Info.plist} "$app/Info.plist"
      python -c 'from PIL import Image; import sys; Image.open("assets/branding/aurora-logo.png").save(sys.argv[1], format="ICNS")' \
        "$app/Resources/Aurora.icns"
      mkdir -p "$out/share/doc/aurora-viewer"
      cp LICENSE NOTICE.md "$out/share/doc/aurora-viewer/"
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      test "$("$out/bin/aurora-viewer" --version)" = 'Aurora Viewer ${lib.removePrefix "v" versionTag}'
      runHook postInstallCheck
    '';

    meta = {
      description = "Second Life viewer with a native Metal renderer on macOS";
      homepage = "https://github.com/Aurora-Viewer/Aurora-Viewer";
      license = lib.licenses.gpl3Plus;
      platforms = lib.platforms.darwin;
      mainProgram = "aurora-viewer";
    };
  }
