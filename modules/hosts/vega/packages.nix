{inputs, ...}: {
  # OrbStack 2.2.5 includes the Linux kernel fix for CVE-2026-98432.
  overlays.orbstack = final: prev: {
    orbstack =
      if prev.lib.versionAtLeast prev.orbstack.version "2.2.5"
      then prev.orbstack
      else
        prev.orbstack.overrideAttrs {
          version = "2.2.5-21124";
          src = final.fetchurl {
            url = "https://cdn-updates.orbstack.dev/arm64/OrbStack_v2.2.5_21124_arm64.dmg";
            hash = "sha256-8riH0moh4KEhR+sAUpd4J5Syb0Yfd8a5zftX9XatXm0=";
          };
        };
  };

  darwin.vega = {
    lib,
    pkgs,
    ...
  }: let
    orca-slicer = pkgs.callPackage ../../../packages/orca-slicer-bin/package.nix {
      src = inputs.orca-slicer-dmg;
      # The pin evaluates to the bare DMG; its version is in the lock.
      inherit ((lib.importJSON ../../../.tack/pins.lock.json).orca-slicer-dmg) version;
    };
  in {
    # Apps live in /Applications/Nix Apps, where the Dock and Raycast find them.
    environment.systemPackages = with pkgs; [
      moonlight-qt
      orca-slicer
      raycast
      ghostty-bin
      ghostty-bin.terminfo
      element-desktop
      obsidian
      orbstack
      slack
      the-unarchiver
      zed-editor
    ];
  };
}
