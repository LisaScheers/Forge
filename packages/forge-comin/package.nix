{
  callPackage,
  src,
}:
(callPackage "${src}/nix/package.nix" {}).overrideAttrs {
  patches = [./executor.patch ./metrics.patch];
}
