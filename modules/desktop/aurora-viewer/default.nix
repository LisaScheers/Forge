{
  inputs,
  lib,
  ...
}: {
  overlays.aurora-viewer = final: _prev: {
    aurora-viewer = final.callPackage ../../../packages/aurora-viewer/package.nix {source = inputs.aurora-viewer;};
  };
  perSystem = {pkgs, ...}:
    lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      packages.aurora-viewer = pkgs.aurora-viewer;
    };

  den.aspects.aurora-viewer.homeManager = {pkgs, ...}: {
    home.packages = [pkgs.aurora-viewer];
  };
}
