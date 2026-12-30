# Single declarative entry point for materializing Tack's patched trees without
# triggering `.tack/default.nix`'s `_nested` scan over every pin (which fetches
# private inputs such as `comic-code-fonts` on hosts without GitHub credentials).
#
# Declare any pin whose own `.tack` ships patched trees in `nestedPins` below.
# `checks.tack-pins` asserts that Tack's full `_patched._nested` contains no
# unaccounted derivations so future required nested patches never disappear.
{
  tackDir ? ../.tack,
  system ? builtins.currentSystem,
  nestedPins ? [],
}: let
  tackPath =
    if builtins.isPath tackDir
    then tackDir
    else /. + tackDir;
  imported = import tackPath;
  resolved =
    if builtins.isFunction imported || (builtins.isAttrs imported && imported ? __functor)
    then imported {inherit system;}
    else imported;
  patched = resolved._patched;
  own =
    if patched ? type && patched.type == "derivation"
    then {inherit patched;}
    else builtins.removeAttrs patched ["_nested"];

  # Fetch only explicitly declared nested Tack projects without evaluating
  # their flake.nix (which may depend on their not-yet-materialized patches).
  fetchTreeKeys = {
    type = null;
    owner = null;
    repo = null;
    host = null;
    url = null;
    id = null;
    ref = null;
    rev = null;
    narHash = null;
    lastModified = null;
    revCount = null;
    submodules = null;
    shallow = null;
    allRefs = null;
    name = null;
    lfs = null;
    exportIgnore = null;
    verifyCommit = null;
    keytype = null;
    publicKey = null;
    publicKeys = null;
    dirtyRev = null;
    dirtyShortRev = null;
    unpack = null;
    treeHash = null;
  };
  lock = builtins.fromJSON (builtins.readFile (tackPath + "/pins.lock.json"));
  fetchSource = name: let
    node = lock.${name} or (throw "tack-patched: declared nested pin '${name}' has no lock entry");
  in
    if (node.type or "") == "path"
    then
      if builtins.substring 0 1 node.path == "/"
      then /. + node.path
      else tackPath + ("/" + node.path)
    else (builtins.fetchTree (builtins.intersectAttrs fetchTreeKeys node)).outPath;
  patchTools =
    if lock ? nixpkgs
    then
      import (fetchSource "nixpkgs") {
        inherit system;
        config = {};
        overlays = [];
      }
    else null;
  nested = builtins.listToAttrs (map (entry: let
      name =
        if builtins.isAttrs entry
        then entry.name
        else entry;
      subdir =
        if builtins.isAttrs entry && entry ? dir
        then "/" + entry.dir
        else "";
      subImported = import (fetchSource name + subdir + "/.tack");
      subResolved =
        if builtins.isFunction subImported || (builtins.isAttrs subImported && subImported ? __functor)
        then
          subImported (
            {inherit system;}
            // (
              if patchTools != null
              then {pkgs = patchTools;}
              else {}
            )
          )
        else subImported;
      subPatched = subResolved._patched;
    in {
      inherit name;
      value =
        (
          if subPatched ? type && subPatched.type == "derivation"
          then {patched = subPatched;}
          else builtins.removeAttrs subPatched ["_nested"]
        )
        // {recurseForDerivations = true;};
    })
    nestedPins);
in
  own
  // (
    if nested == {}
    then {}
    else {
      _nested = nested // {recurseForDerivations = true;};
    }
  )
