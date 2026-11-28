{inputs, ...}: {
  nixos.base.imports = [inputs.disko.nixosModules.disko];
}
