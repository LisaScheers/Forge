# Upstream's signed macOS build. `src` is the DMG from the orca-slicer-dmg tack
# pin; nixpkgs' orca-slicer builds only for Linux.
{
  lib,
  stdenvNoCC,
  _7zz,
  src,
  version,
}:
stdenvNoCC.mkDerivation {
  pname = "orca-slicer-bin";
  inherit src version;

  # The DMG is APFS, which undmg cannot read.
  nativeBuildInputs = [_7zz];
  unpackPhase = ''
    runHook preUnpack
    7zz x -snld "$src" OrcaSlicer.app >/dev/null
    runHook postUnpack
  '';

  dontConfigure = true;
  dontBuild = true;
  # Fixup would rewrite binaries and break the code signature.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications"
    cp -R OrcaSlicer.app "$out/Applications/"
    runHook postInstall
  '';

  meta = {
    description = "G-code generator for 3D printers";
    homepage = "https://github.com/OrcaSlicer/OrcaSlicer";
    license = lib.licenses.agpl3Only;
    platforms = lib.platforms.darwin;
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
}
