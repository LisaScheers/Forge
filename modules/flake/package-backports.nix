{
  # Nixpkgs #607930 restores the application's Python distribution name.
  # Self-retire once the pin includes the upstream fix.
  overlays.uefi-firmware-metadata = final: prev: {
    uefi-firmware-parser =
      if prev.uefi-firmware-parser.pname == "uefi-firmware-parser"
      then final.python3Packages.toPythonApplication final.python3Packages.uefi-firmware
      else prev.uefi-firmware-parser;
  };
}
