{
  config,
  inputs,
  ...
}: let
  host = "vega";
  system = "aarch64-darwin";
in {
  den.hosts.${system}.${host}.instantiate = inputs.nix-darwin.lib.darwinSystem;
  den.aspects.base.darwin = config.darwin.base;
  den.aspects.${host} = {
    includes = [config.den.aspects.base];
    darwin = config.darwin.${host};
  };
  darwin.${host} = {
    networking.hostName = host;
    imports = [config.darwin.home-manager];
    home-manager.users.lisa = config.home.lisa-vega;
    users.users.lisa.home = "/Users/lisa";
  };
  deploy.hosts.${host} = {
    hostname = "localhost";
    sshUser = "lisa";
    interactiveSudo = true;
  };
}
