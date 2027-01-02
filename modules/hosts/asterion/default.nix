{config, ...}: let
  inherit (config.den) aspects;
  host = "asterion";
  system = "aarch64-linux";
in {
  network.${host}.tailscale = "100.90.119.32";
  den.hosts.${system}.${host} = {
    # Offline test device. Retain the manual deploy-rs checks and standalone home.
    active = false;
    deploy.enable = true;
    deploy.sshUser = "root";
    aspect = {
      name = host;
      includes = [
        aspects.base
        aspects.apple-silicon
        aspects.home-manager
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
        aspects.lisa
        aspects.workstation
        aspects.ssh-public-keys
      ];
      homeManager.imports = [config.flake.modules.homeManager.lisa-asterion-local];
    };
  };
}
