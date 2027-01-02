{
  config,
  inputs,
  ...
}: let
  lix = {pkgs, ...}: {
    # Lix releases from Nixpkgs are built by Hydra and come from cache.nixos.org.
    nix.package = pkgs.lixPackageSets.latest.lix;
    nix.nixPath = ["nixpkgs=${inputs.nixpkgs}"];
    nix.settings.nix-path = ["nixpkgs=${inputs.nixpkgs}"];
    nix.registry.nixpkgs.flake = inputs.nixpkgs;
  };
  base = {
    nixpkgs.config.allowUnfree = true;
    nixpkgs.overlays = [config.flake.overlays.default];
    nix.gc = {
      automatic = true;
      options = "--delete-older-than 14d";
    };
  };
in {
  den.aspects.lix.nixos = lix;
  den.aspects.lix.darwin = lix;
  den.aspects.base.nixos = {
    imports = [base];
    # After Atlas's 03:00 UTC pg_dumpall and Nook's 04:30 UTC backup pull.
    nix.gc.dates = "05:00";
  };
  den.aspects.base.darwin = base;

  den.aspects.lisa.homeManager = {
    lib,
    pkgs,
    osConfig ? null,
    ...
  }: {
    nix.package = lib.mkDefault (
      if osConfig != null
      then osConfig.nix.package
      # Standalone homes use Lix, as every host does.
      else pkgs.lixPackageSets.latest.lix
    );
    nix.nixPath = ["nixpkgs=${inputs.nixpkgs}"];
    nix.keepOldNixPath = false;
    # Home Manager writes ~/.config/nix/nix.conf from these; set user Nix
    # options here, never through xdg.configFile, which this would replace.
    nix.settings.nix-path = ["nixpkgs=${inputs.nixpkgs}"];
    nix.settings.experimental-features = ["nix-command" "flakes"];
    nix.registry.nixpkgs.flake = inputs.nixpkgs;
  };
}
