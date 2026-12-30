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
    users.lisa = {};
  };
  den.aspects.${host} = {
    includes = [
      config.den.aspects.home-manager
    ];
    darwin.networking.hostName = host;
    darwin.users.users.lisa.home = "/Users/lisa";
  };
}
