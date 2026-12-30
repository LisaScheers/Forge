{
  config,
  inputs,
  ...
}: let
  inherit (config.den) aspects;
  host = "vega";
  system = "aarch64-darwin";
in {
  network.${host}.tailscale = "100.111.231.48";
  den.hosts.${system}.${host} = {
    instantiate = inputs.nix-darwin.lib.darwinSystem;
    deploy = {
      enable = true;
      hostname = "localhost";
      sshUser = "lisa";
      interactiveSudo = true;
    };
    aspect = {
      name = host;
      includes = [
        aspects.base
        aspects.deployment-reporter
        aspects.home-manager
      ];
      darwin = {
        networking.hostName = host;
        imports = [
          config.flake.modules.darwin.vega-local
        ];
        users.users.lisa.home = "/Users/lisa";
      };
    };
    users.lisa.aspect = {
      name = "lisa@${host}";
      includes = [
        aspects.lisa
        aspects.workstation
        aspects.ssh-public-keys
        aspects.mutable-preferences
        aspects.t3-code
        aspects.aurora-viewer
        aspects.aurora-control
      ];
      homeManager.imports = [config.flake.modules.homeManager.lisa-vega-local];
    };
  };
}
