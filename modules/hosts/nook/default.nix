{config, ...}: let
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
    aspect = {
      name = host;
      includes = [
        config.den.aspects.nginx
        config.den.aspects.home-manager
        config.den.aspects.cognee-backup
        config.den.aspects.postgresql-backup-pull
        config.den.aspects.session-backup-server
        config.den.aspects.forge-comin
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
        config.den.aspects.lisa
      ];
      homeManager.imports = [config.flake.modules.homeManager.lisa-nook-local];
    };
  };
}
