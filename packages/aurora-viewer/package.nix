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
  inherit (pin) version;
  # Upstream's release builds report the tag; this build adds the commit.
  versionTag = "${pin.tag}+macos.${builtins.substring 0 8 pin.rev}";
in
  rustPlatform.buildRustPackage {
    pname = "aurora-viewer";
    inherit version;

    src = source;

    cargoHash = "sha256-KwAZtg7czh1kVS11tYrwDxN8B8vYc29u4ScOjVQxkTA=";

    # The source patches are tack patches on the aurora-viewer pin. This one
    # patches the vendored wgpu-hal so it leaves the debug views that
    # metal-outlined-debug-view.patch moves into a function as a call.
    prePatch = ''
      patch -d "$(echo "$cargoDepsCopy"/source-git-0/wgpu-hal-*)" -p1 < ${./wgpu-hal-outlined-functions.patch}
    '';

    nativeBuildInputs = [cmake pkg-config (python3.withPackages (ps: [ps.pillow]))];
    buildInputs = [apple-sdk_15 aws-lc];
    cargoBuildFlags = ["-p" "aurora-viewer"];
    cargoTestFlags = ["--workspace"];
    # This existing HTTP fixture intermittently times out, including in isolation.
    # Exercise it separately from the rest of the complete suite.
    checkFlags = ["--skip" "viewer_statistics_leave_on_arrival_every_five_minutes_and_at_logout"];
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
