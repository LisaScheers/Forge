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
    users.lisa = {};
  };
  den.aspects.${host} = {
    includes = [
      config.den.aspects.nook-hardware
      config.den.aspects.home-manager
    ];
    nixos.networking.hostName = host;
  };
  deploy.hosts.${host} = {};
}
