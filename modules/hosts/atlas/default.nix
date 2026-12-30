{config, ...}: let
  inherit (config.den) aspects;
  host = "atlas";
  system = "x86_64-linux";
in {
  network.${host} = {
    tailscale = "100.87.26.75";
    ssh = {
      user = "lisa";
      identityFile = "~/.ssh/lisa@atlas.pub";
    };
  };
  den.hosts.${system}.${host} = {
    deploy.enable = true;
    aspect = {
      name = host;
      includes = [
        aspects.base
        aspects.deployment-reporter
        aspects.server
        aspects.authentik
        aspects.matrix
        aspects.matrix-volume
        aspects.postgresql-restore-guard
        aspects.postgresql-backup-reader
        aspects.auto-sync-update
      ];
      nixos = {
        networking.hostName = host;
        imports = [
          config.flake.modules.nixos.atlas-local
          config.flake.modules.nixos.atlas-hardware
        ];
      };
    };
  };
}
