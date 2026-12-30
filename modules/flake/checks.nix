{
  config,
  inputs,
  lib,
  options,
  withSystem,
  ...
}: let
  root = config.flake-root;
  entryPoint = root + /modules/security/agenix/_secrets.nix;
  nixFiles =
    builtins.filter (path: lib.hasSuffix ".nix" (toString path))
    (lib.filesystem.listFilesRecursive (root + /modules));
  features =
    builtins.filter (
      path:
        path != entryPoint
    )
    nixFiles;
  allowed = [
    "_class"
    "_file"
    "_module"
    "imports"
    "options"
    "config"
    "disabledModules"
    "den"
    "nixos"
    "darwin"
    "home"
    "overlays"
    "ci"
    "flake"
    "perSystem"
    "systems"
    "debug"
    "secrets"
    "network"
    "deploy"
  ];
  validFeature = path: let
    value = import path;
    module =
      if builtins.isFunction value
      then value {inherit config inputs lib options withSystem;}
      else value;
    relative = lib.removePrefix (toString root) (toString path);
  in
    builtins.isAttrs module
    && !lib.hasInfix "/_" relative
    && builtins.all (name: builtins.elem name allowed) (builtins.attrNames module);
  invalid = builtins.filter (path: !validFeature path) features;

  # Every pin needs a reference, so deleting a feature cannot leave its pin behind.
  pins = builtins.attrNames (builtins.removeAttrs (lib.importJSON (root + /.tack/pins.lock.json)) ["$declared"]);
  sources = lib.concatMapStrings builtins.readFile (nixFiles ++ [(root + /flake.nix)]);
  referenced = name: let
    word = "${name}([^a-zA-Z0-9_'-]|$)";
  in
    builtins.length (builtins.split "[iI]nputs\\.${word}|inherit \\(inputs\\)[^;]* ${word}" sources) > 1;
  unreferenced = builtins.filter (name: !referenced name) pins;
in {
  perSystem = {pkgs, ...}: {
    checks.dendritic = assert lib.assertMsg (invalid == [])
    "Non-top-level or hidden Nix features: ${lib.concatMapStringsSep ", " toString invalid}";
      pkgs.runCommand "dendritic-module-boundary" {} ''
        printf '%s\n' '${toString (builtins.length features)} top-level feature modules checked' > "$out"
      '';
    checks.tack-pins = assert lib.assertMsg (unreferenced == [])
    "Pins no module or flake.nix references; remove them from .tack/pins.toml: ${lib.concatStringsSep ", " unreferenced}";
      pkgs.runCommand "tack-pins-referenced" {} ''
        printf '%s\n' '${toString (builtins.length pins)} pins referenced' > "$out"
      '';
  };
}
