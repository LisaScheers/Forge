{inputs, ...}: {
  den.aspects.base.nixos.imports = [inputs.disko.nixosModules.disko];
}
