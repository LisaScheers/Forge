{inputs, ...}: {
  nixos.nook.nixpkgs.overlays = [
    (final: _prev: {
      nookApps = inputs.nixpkgs-nook-apps.legacyPackages.${final.stdenv.hostPlatform.system};
    })
  ];
}
