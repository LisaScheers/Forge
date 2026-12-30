{inputs, ...}: {
  # Zed runs on the workstations, configured by the other files here.
  den.aspects.workstation.homeManager.programs.zed-editor.enable = true;
  # Vega installs Zed Nightly system-wide; Asterion selects its own build.
  flake.modules.homeManager.lisa-vega-local.programs.zed-editor.package = null;
  overlays.zed = final: _prev: {
    # Use Zed's own Nixpkgs pin and build unchanged so zed.cachix.org has the result.
    zed-editor = inputs.zed.packages.${final.stdenv.hostPlatform.system}.default;
  };
  perSystem = {pkgs, ...}: {packages.zed-editor = pkgs.zed-editor;};
}
