{
  config,
  inputs,
  lib,
  ...
}: let
  profile = marker: {
    options.marker = lib.mkOption {type = lib.types.str;};
    config.marker = marker;
  };
  fixture = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} {
    imports = [./profiles.nix inputs.den.flakeModule];
    den.aspects.base = {};
    den.systems = [];
    systems = [];
    den.aspects.example.nixos = profile "nixos";
    den.aspects.example.darwin = profile "darwin";
    den.aspects.example.homeManager = profile "home";
  };
  evaluate = class: module:
    (lib.evalModules {
      inherit class;
      modules = [module];
    }).config.marker;
  valid =
    evaluate "nixos" fixture.config.flake.modules.nixos.example
    == "nixos"
    && evaluate "darwin" fixture.config.flake.modules.darwin.example == "darwin"
    && evaluate "homeManager" fixture.config.flake.modules.homeManager.example == "home"
    && evaluate "homeManager" (fixture.config.den.lib.aspects.resolve "homeManager" fixture.config.den.aspects.example) == "home"
    && !(builtins.tryEval (evaluate "homeManager" fixture.config.flake.modules.nixos.example)).success;
  # just features relies on this lookup finding a host's files and nothing else.
  lookup = config.flake.lib.profileFiles;
  lookupWorks =
    builtins.elem "modules/hosts/nook/default.nix" (lookup "nixos" "nook")
    && !(builtins.elem "modules/hosts/atlas/default.nix" (lookup "nixos" "nook"))
    && lookup "nixos" "no-such-profile" == []
    && !(builtins.tryEval (lookup "network" "nook")).success;
in {
  perSystem = {pkgs, ...}: {
    checks.profiles =
      assert lib.assertMsg valid "Profiles must preserve their module class and public exports";
      assert lib.assertMsg lookupWorks "flake.lib.profileFiles must list exactly the files that bind a profile";
        pkgs.runCommand "profile-classes" {} ''
          touch "$out"
        '';
  };
}
