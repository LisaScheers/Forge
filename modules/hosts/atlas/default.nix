{config, ...}: let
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
    aspect = {
      name = host;
      includes = [
        config.den.aspects.nginx
        config.den.aspects.authentik
        config.den.aspects.matrix
        config.den.aspects.matrix-volume
        config.den.aspects.postgresql-restore-guard
        config.den.aspects.postgresql-backup-reader
        config.den.aspects.auto-sync-update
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
