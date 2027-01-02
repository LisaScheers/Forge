{config, ...}: let
  inherit (config.den) aspects;
  host = "nook";
  system = "x86_64-linux";
in {
  network.${host} = {
    lan = "192.168.111.2";
    tailscale = "100.106.233.104";
    ssh = {
      user = "lisa";
      identityFile = "~/.ssh/home-server.pub";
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
        aspects.home-manager
        aspects.cognee-backup
        aspects.postgresql-backup-pull
        aspects.session-backup-server
        aspects.forge-comin
      ];
      nixos = {
        networking.hostName = host;
        imports = [
          config.flake.modules.nixos.nook-local
          config.flake.modules.nixos.nook-hardware
        ];
      };
    };
    users.lisa.aspect = {
      name = "lisa@${host}";
      includes = [
        aspects.lisa
      ];
      homeManager.imports = [config.flake.modules.homeManager.lisa-nook-local];
    };
  };
}
