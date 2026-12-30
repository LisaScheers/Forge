{
  config,
  inputs,
  lib,
  options,
  ...
}: let
  inherit (config) den;
  # Keep the published flake-parts class modules usable outside Den, including
  # the old home names and the integrated homes on host modules.
  publicName = builtins.replaceStrings ["@"] ["-"];
  exports = class:
    lib.mapAttrs' (name: aspect: let
      resolved = den.lib.aspects.resolve class aspect;
      homes = lib.filterAttrs (key: _: lib.hasSuffix "@${name}" key) den.aspects;
      os = builtins.elem class ["nixos" "darwin"];
      hm = inputs.home-manager."${class}Modules".home-manager;
    in
      lib.nameValuePair (publicName name) {
        imports =
          [resolved]
          ++ lib.optional (os && (name == "home-manager" || homes != {})) hm
          ++ lib.optional (class == "homeManager" && lib.hasPrefix "lisa@" name) config.flake.modules.homeManager.lisa;
        config = lib.optionalAttrs (os && homes != {}) {
          home-manager.users =
            lib.mapAttrs' (key: _:
              lib.nameValuePair (lib.removeSuffix "@${name}" key)
              config.flake.modules.homeManager.${publicName key})
            homes;
        };
      }) (lib.filterAttrs (_: aspect: aspect ? ${class}) den.aspects);
in {
  imports = [inputs.flake-parts.flakeModules.modules];
  options.overlays = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.raw;
    default = {};
    description = "Package overlays owned by their features.";
  };
  config.den.schema.host.includes = [den.aspects.base];
  config.flake.modules = lib.genAttrs ["nixos" "darwin" "homeManager"] exports;
  config.flake.lib.profileFiles = class: profile:
    assert lib.assertMsg (builtins.elem class ["nixos" "darwin" "home"]) "Unknown module class ${class}";
    let
      key =
        if class == "home"
        then "homeManager"
        else class;
      binds = definition: lib.any (name: publicName name == profile && (definition.value.aspects.${name} ? ${key} || definition.value.aspects.${name} ? includes)) (lib.attrNames (definition.value.aspects or {}));
      relative = file: let
        inStore = builtins.match "${builtins.storeDir}/[^/]+/(.*)" (toString file);
      in
        if inStore == null
        then toString file
        else builtins.head inStore;
    in
      lib.sort lib.lessThan (map (d: relative d.file) (lib.filter binds options.den.definitionsWithLocations));
}
