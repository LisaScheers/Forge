{
  flake.modules.nixos.asterion-local = {pkgs, ...}: let
    notify = pkgs.writeShellScript "comin-notify" ''
      ${pkgs.util-linux}/bin/wall "Forge $COMIN_GIT_SHA $COMIN_PHASE: $COMIN_STATUS. Check sudo comin status and sudo comin confirmation show."
    '';
  in {
    services.comin = {
      deployConfirmer.mode = "manual";
      postBuildCommand = notify;
      postDeploymentCommand = notify;
    };
  };
}
