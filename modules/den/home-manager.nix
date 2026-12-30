{
  config,
  inputs,
  lib,
  withSystem,
  ...
}: let
  settings = {
    backupFileExtension = "before-nix-home-manager";
    useGlobalPkgs = true;
    useUserPackages = true;
  };
  homes =
    lib.concatMap (host:
      map (user: {
        inherit (host) active system;
        inherit (user) aspect;
        name = "${user.userName}@${host.name}";
      }) (lib.filter (user: builtins.elem "homeManager" user.classes) (lib.attrValues host.users)))
    (lib.concatMap lib.attrValues (lib.attrValues config.den.hosts));
  activeHomes = builtins.filter (home: home.active) homes;
in {
  den.aspects.home-manager.nixos.home-manager = settings;
  den.aspects.home-manager.darwin.home-manager = settings;

  # Standalone builds use the flake's overlays and remain independent of
  # osConfig. Den supplies osConfig by default for a host-qualified home.
  den.homes = lib.mkMerge (map ({
      system,
      name,
      aspect,
      ...
    }: {
      ${system}.${name} = {
        inherit aspect;
        pkgs = withSystem system ({pkgs, ...}: pkgs);
        instantiate = inputs.home-manager.lib.homeManagerConfiguration;
      };
    })
    homes);
  flake.checks = lib.mkMerge (map ({
      system,
      name,
      ...
    }: {
      ${system}."home-${name}" = config.flake.homeConfigurations.${name}.activationPackage;
    })
    activeHomes);
  ci.targets =
    map ({
      system,
      name,
      ...
    }: {
      target = ''homeConfigurations."${name}".activationPackage'';
      inherit system;
      checks = ["home-${name}"];
    })
    activeHomes;
}
