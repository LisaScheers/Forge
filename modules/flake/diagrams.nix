{
  config,
  inputs,
  lib,
  ...
}: let
  inherit (config) den;
  diagram = inputs.den-diagram.lib;
  fleetCapture = den.lib.capture.captureFleet {};
  hosts = lib.concatMap builtins.attrNames (lib.attrValues den.hosts);
in {
  flake.diagrams = lib.genAttrs hosts (name:
    diagram.toMermaid (diagram.graph.userDeclaredOnly (diagram.projectScope {
      inherit fleetCapture name;
      kind = "host";
    })));
}
