{
  config,
  inputs,
  ...
}: let
  host = "vega";
  system = "aarch64-darwin";
in {
  den.hosts.${system}.${host} = {
    instantiate = inputs.nix-darwin.lib.darwinSystem;
    deploy = {
      hostname = "localhost";
      sshUser = "lisa";
      interactiveSudo = true;
    };
    aspect = {
      name = host;
      includes = [
        config.den.aspects.home-manager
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
        config.den.aspects.lisa
        config.den.aspects.workstation
        config.den.aspects.mutable-preferences
        config.den.aspects.t3-code
        config.den.aspects.aurora-viewer
        config.den.aspects.aurora-control
      ];
      homeManager.imports = [config.flake.modules.homeManager.lisa-vega-local];
    };
  };
}
