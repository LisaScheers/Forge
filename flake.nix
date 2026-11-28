# Inputs are tack pins in .tack/pins.toml, not flake inputs; the resolver in
# .tack/default.nix reads them from .tack/pins.lock.json.
{
  description = "Multi-host Nix configuration for Darwin and NixOS";

  outputs = {self, ...} @ args: let
    tackInputs = (import ./.tack) {overrides = args.tackOverrides or {};};
    inputs = tackInputs // {inherit self;};
  in
    tackInputs.flake-parts.lib.mkFlake {inherit inputs;} (tackInputs.import-tree ./modules);
}
