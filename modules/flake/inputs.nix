{
  lib,
  inputs,
  ...
}: {
  options.flake-root = lib.mkOption {
    type = lib.types.path;
    description = ''
      Provides `config.flake-root` with the path to the flake root.
    '';
    default = ../..;
  };

  # Pins live in .tack/pins.toml; `nix run .#tack` runs the pinned tack.
  config.perSystem = {pkgs, ...}: {
    packages.tack = inputs.tack.packages.${pkgs.stdenv.hostPlatform.system}.default;
  };
}
