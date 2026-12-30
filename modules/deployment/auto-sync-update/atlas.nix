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
    }) prepare activate;
    rebuild = pkgs.writeShellApplication {
      name = "forge-rebuild";
      runtimeInputs = [config.nix.package pkgs.coreutils prepare activate];
      text = ''
        [[ $1 == --flake && $2 == *#atlas ]]
        source_url=''${2%#atlas}
        forge-prepare "$source_url"
        nix build --out-link /var/lib/forge/candidate "$source_url#nixosConfigurations.atlas.config.system.build.toplevel"
        forge-activate switch "$(readlink -e /var/lib/forge/candidate)"
      '';
    };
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
