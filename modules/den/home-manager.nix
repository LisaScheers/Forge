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
        inherit (host) system active;
        inherit (user) aspect;
        name = "${user.userName}@${host.name}";
      }) (lib.filter (user: builtins.elem "homeManager" user.classes) (lib.attrValues host.users)))
    (lib.concatMap lib.attrValues (lib.attrValues config.den.hosts));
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
    homes);
  # Active hosts build the integrated home. Keep the standalone derivation
  # evaluable, and still build homes whose host is outside routine builds.
  ci.evaluateOnly = lib.mkMerge (map (home: {
      ${home.system} = lib.optional home.active "home-${home.name}";
    })
    homes);
}
