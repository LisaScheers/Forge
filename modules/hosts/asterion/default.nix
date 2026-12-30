{config, ...}: let
  host = "asterion";
  system = "aarch64-linux";
in {
  den.hosts.${system}.${host} = {
    deploy.sshUser = "root";
    users.lisa = {};
  };
  den.aspects.${host} = {
    includes = [
      config.den.aspects.apple-silicon
      config.den.aspects.asterion-hardware
      config.den.aspects.asterion-gpu
      config.den.aspects.asterion-gpu-boot
      config.den.aspects.asterion-audio
      config.den.aspects.home-manager
    ];
    nixos.networking.hostName = host;
  };
}
