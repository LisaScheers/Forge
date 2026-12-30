{
  config,
  inputs,
  lib,
  options,
  ...
}: let
  inherit (config) den;
  inherit (den.lib.aspects) resolve;
  hosts = lib.concatMap lib.attrValues (lib.attrValues den.hosts);

  # Den synthesizes empty aspect entries for registered entities, even
  # when they have an explicit inline aspect. Export the real ones below.
  capabilities = removeAttrs den.aspects (map (h: h.name) hosts ++ lib.concatMap builtins.attrNames (lib.attrValues den.homes));

  # These exports are for consumers of the original flake.modules API.
  # Den builds the fleet directly from each entity's aspect.
  shared = class:
    lib.mapAttrs (name: aspect: {
      imports =
        [(resolve class aspect)]
        ++ lib.optional (name == "home-manager") inputs.home-manager."${class}Modules".home-manager;
    }) (lib.filterAttrs (_: aspect: aspect ? ${class}) capabilities);
  forHost = host: let
    inherit (host) class name;
    users = lib.filterAttrs (_: user: builtins.elem "homeManager" user.classes) host.users;
    homes = lib.mapAttrs (_: user: resolve "homeManager" user.aspect) users;
  in {
    ${class}.${name} = {
      imports =
        [(resolve class host.aspect)]
        ++ lib.optional (homes != {}) inputs.home-manager."${class}Modules".home-manager;
      config = lib.optionalAttrs (homes != {}) {home-manager.users = homes;};
    };
    homeManager = lib.mapAttrs' (user: module: lib.nameValuePair "${user}-${name}" module) homes;
  };
  relative = file: let
    inStore = builtins.match "${builtins.storeDir}/[^/]+/(.*)" (toString file);
  in
    if inStore == null
    then toString file
    else builtins.head inStore;
in {
  imports = [inputs.flake-parts.flakeModules.modules];
  options.overlays = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.raw;
    default = {};
    description = "Package overlays owned by their features.";
  };
  config.den.schema.host.includes = [den.aspects.base];
  config.flake.modules = lib.mkMerge (
    [(lib.genAttrs ["nixos" "darwin" "homeManager"] shared)] ++ map forHost hosts
  );
  config.flake.lib.profileFiles = class: profile:
    assert lib.assertMsg (builtins.elem class ["nixos" "darwin" "home"]) "Unknown module class ${class}";
    let
      key =
        if class == "home"
        then "homeManager"
        else class;
      sources = option: matches:
        map (d: relative d.file) (lib.filter (d: matches d.value) option.definitionsWithLocations);
      local = sources options.flake (value: builtins.isAttrs value && (value ? modules.${key}."${profile}-local" || value ? modules.${key}.${profile}));
      aspects = sources options.den (value:
        value ? aspects.${profile}.${key}
        || (den ? aspects.${profile}.${key} && value ? aspects.${profile}.includes)
        || lib.any (system: value ? hosts.${system}.${profile}.aspect.${key}) (lib.attrNames (value.hosts or {})));
    in
      lib.sort lib.lessThan (lib.unique (lib.remove "modules/flake/profiles.nix" (local ++ aspects)));
}
