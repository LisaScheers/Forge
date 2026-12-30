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
  # A second Home Manager account must not inherit the selected user's
  # personal settings, even when both share a capability on the same host.
  multiUser = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} ({config, ...}: {
    imports = [inputs.den.flakeModule];
    den.systems = ["x86_64-linux"];
    den.schema.user.classes = ["homeManager"];
    den.aspects.common.homeManager.home.sessionVariables.SHARED = "yes";
    den.aspects.personal.homeManager.home.sessionVariables.PRIVATE = "yes";
    den.hosts.x86_64-linux.fixture = {
      aspect = {
        name = "fixture";
        nixos.users.users = lib.genAttrs ["owner" "guest"] (_: {isNormalUser = true;});
      };
      users.owner.aspect = {
        name = "owner";
        includes = [config.den.aspects.common config.den.aspects.personal];
        homeManager.home.stateVersion = "26.11";
      };
      users.guest.aspect = {
        name = "guest";
        includes = [config.den.aspects.common];
        homeManager.home.stateVersion = "26.11";
      };
    };
  });
  recipients = multiUser.config.flake.nixosConfigurations.fixture.config.home-manager.users;
  routing =
    recipients.owner.home.sessionVariables.PRIVATE == "yes"
    && recipients.guest.home.sessionVariables.SHARED == "yes"
    && !(recipients.guest.home.sessionVariables ? PRIVATE);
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
    && builtins.elem "modules/services/media.nix" (lookup "nixos" "nook")
    && lookup "home" "nook" == []
    && lookup "nixos" "no-such-profile" == []
    && !(builtins.tryEval (lookup "network" "nook")).success;
in {
  perSystem = {pkgs, ...}: {
    checks.profiles =
      assert lib.assertMsg routing "Personal configuration must reach only its recipient";
      assert lib.assertMsg valid "Profiles must preserve their module class and public exports";
      assert lib.assertMsg lookupWorks "flake.lib.profileFiles must list exactly the files that bind a profile";
        pkgs.runCommand "profile-classes" {} ''
          touch "$out"
        '';
  };
}
