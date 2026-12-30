{config, ...}: let
  host = "asterion";
  system = "aarch64-linux";
in {
  den.hosts.${system}.${host} = {
    deploy.sshUser = "root";
    aspect = {
      name = host;
      includes = [
        config.den.aspects.apple-silicon
        config.den.aspects.home-manager
        config.den.aspects.forge-comin
      ];
      nixos = {
        networking.hostName = host;
        imports = [
          config.flake.modules.nixos.asterion-local
          config.flake.modules.nixos.asterion-hardware
          config.flake.modules.nixos.asterion-gpu
          config.flake.modules.nixos.asterion-gpu-boot
          config.flake.modules.nixos.asterion-audio
        ];
      };
    };
    users.lisa.aspect = {
      name = "lisa@${host}";
      includes = [
        config.den.aspects.lisa
        config.den.aspects.workstation
      ];
      homeManager.imports = [config.flake.modules.homeManager.lisa-asterion-local];
    };
  };
}
