{inputs, ...}: {
  nixos.apple-silicon.imports = [inputs.nixos-apple-silicon.nixosModules.default];
}
