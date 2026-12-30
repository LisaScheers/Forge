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
  };
  den.aspects.${host} = {
    includes = [
      config.den.aspects.atlas-hardware
    ];
    nixos.networking.hostName = host;
  };
  deploy.hosts.${host} = {};
}
