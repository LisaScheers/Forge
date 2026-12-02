{inputs, ...}: {
  overlays.asahi-firmware-j516s = final: _prev: {
    asahi-firmware-j516s = final.callPackage ../../../packages/asahi-firmware-j516s/package.nix {
      asahiInstallerSource = inputs.asahi-installer;
    };
  };
  perSystem = {pkgs, ...}: {
    packages.asahi-firmware-j516s = pkgs.asahi-firmware-j516s;
  };
}
