{
  config,
  inputs,
  lib,
  ...
}: let
  inherit (config) den;
  diagram = inputs.den-diagram.lib;
  render = kind: entities:
    lib.mapAttrs (name: entity: let
      fleetCapture = den.lib.capture.captureFleet {inherit (entity) class;};
    in
      diagram.toMermaid (diagram.graph.userDeclaredOnly (diagram.projectScope {
        inherit fleetCapture name kind;
      }))) (lib.mergeAttrsList (lib.attrValues entities));
in {
  flake.diagrams = render "host" den.hosts // render "home" den.homes;
}
