# Inputs come from .tack/pins.lock.json, not flake inputs. Declare them with
# flake-file.inputs next to the feature, then run `just write-tack`.
{
  description = "Multi-host Nix configuration for Darwin and NixOS";

  outputs = {self, ...} @ args: let
    tackInputs = (import ./.tack) {overrides = args.tackOverrides or {};};
    inputs = tackInputs // {inherit self;};
  in
    tackInputs.flake-parts.lib.mkFlake {inherit inputs;} (tackInputs.import-tree ./modules);
}
