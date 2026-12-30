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
    users.lisa = {};
  };
  den.aspects.${host} = {
    includes = [
      config.den.aspects.home-manager
    ];
    darwin.networking.hostName = host;
    darwin.users.users.lisa.home = "/Users/lisa";
  };
  deploy.hosts.${host} = {
    hostname = "localhost";
    sshUser = "lisa";
    interactiveSudo = true;
  };
}
