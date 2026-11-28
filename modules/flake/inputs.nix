{
  config,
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

  imports = [
    inputs.flake-file.flakeModules.tack
  ];

  config.flake-file.inputs = {
    # Master on purpose for current packages; the tack lock pins the revision and
    # CI builds every host before a lock update merges.
    nixpkgs.url = "github:NixOS/nixpkgs/master";
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-file.url = "github:denful/flake-file";
    import-tree.url = "github:denful/import-tree";
    tack = {
      url = "github:manic-systems/tack";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  config.flake-file.tack = {
    package = pkgs: inputs.tack.packages.${pkgs.stdenv.hostPlatform.system}.default;
    # Forge consumes nothing downstream; keep its pins closed.
    recomposable = false;
  };

  config.perSystem = {pkgs, ...}: {
    packages.write-tack = config.flake-file.apps.write-tack pkgs;
  };
}
