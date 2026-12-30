{inputs, ...}: {
  flake.modules.nixos.atlas-local = {
    config,
    pkgs,
    lib,
    ...
  }: let
    inherit (pkgs.callPackage ../../../packages/forge-activation/package.nix {
      nix = config.nix.package;
      comin = false;
      extraHoldPaths = config.services.autoSyncUpdate.holdPaths;
      flakeHost = "atlas";
    }) rebuild;
  in {
    environment.etc."forge/revision".text = inputs.self.rev or "uncommitted";
    assertions = [
      {
        assertion = !(config.services.comin.enable or false) && !config.system.autoUpgrade.enable;
        message = "Only the guarded Atlas updater may follow releases";
      }
    ];
    services.autoSyncUpdate = {
      branch = "forge-release";
      expectedOrigin = "https://github.com/LisaScheers/Forge.git";
      rebuildCommand = [(lib.getExe rebuild)];
      enable = true;
      flakeHost = "atlas";
      repositoryPath = "/etc/nix-darwin";
      environmentFile = config.age.secrets.auto-sync-update-env.path;
    };
    age.secrets.auto-sync-update-env = {
      file = ../../security/agenix/secrets/atlas/auto-sync-update-env.age;
      owner = "root";
      group = "root";
      mode = "0400";
    };
  };
}
