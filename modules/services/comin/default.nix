{
  config,
  inputs,
  ...
}: {
  den.aspects.nook.includes = [config.den.aspects.forge-comin];
  den.aspects.asterion.includes = [config.den.aspects.forge-comin];
  den.aspects.asterion.nixos = {pkgs, ...}: let
    notify = pkgs.writeShellScript "comin-notify" ''
      ${pkgs.util-linux}/bin/wall "Forge $COMIN_GIT_SHA $COMIN_PHASE: $COMIN_STATUS. Check sudo comin status and sudo comin confirmation show."
    '';
  in {
    services.comin = {
      deployConfirmer.mode = "manual";
      postBuildCommand = notify;
      postDeploymentCommand = notify;
    };
    # Keep the locked private input available to Lix across garbage collection.
    system.extraDependencies = [inputs.comic-code-fonts.outPath];
  };

  den.aspects.forge-comin.nixos = {
    config,
    pkgs,
    lib,
    ...
  }: let
    prepare = pkgs.writeShellApplication {
      name = "forge-prepare";
      runtimeInputs = [config.nix.package pkgs.jq];
      text = builtins.readFile ./prepare.sh;
    };
    activate = pkgs.writeShellApplication {
      name = "forge-activate";
      runtimeInputs = [config.nix.package pkgs.coreutils pkgs.util-linux];
      text = builtins.readFile ./activate.sh;
    };
  in {
    imports = ["${inputs.comin}/nix/module.nix"];
    services.comin = {
      enable = true;
      package = pkgs.callPackage ../../../packages/forge-comin/package.nix {src = inputs.comin;};
      exporter.listen_address = "127.0.0.1";
      grpc.unix_socket_mode = "0600";
      buildTimeout = 21600;
      buildRetryTimer = 600;
      remotes = [
        {
          name = "origin";
          url = "https://github.com/LisaScheers/Forge.git";
          branches.main.name = "forge-release";
          branches.testing.name = "";
          poller.period = 300;
        }
      ];
    };
    assertions = [
      {
        assertion = !(config.services.autoSyncUpdate.enable or false) && !config.system.autoUpgrade.enable;
        message = "Comin must be the only automatic deployment service";
      }
    ];
    systemd.tmpfiles.rules = ["d /var/lib/forge 0700 root root -"];
    systemd.services.comin = {
      path = [prepare activate];
      unitConfig.ConditionPathExists = ["/var/lib/forge/enable-comin" "!/var/lib/forge/hold"];
      serviceConfig.RestartSec = "30s";
      environment.NIX_USER_CONF_FILES = lib.mkDefault "/dev/null";
      # Only the operator re-enables activation after manual recovery.
      stopIfChanged = false;
    };
  };
}
