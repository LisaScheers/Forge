{inputs, ...}: {
  den.aspects.apple-silicon.nixos.imports = [inputs.nixos-apple-silicon.nixosModules.default];
}
