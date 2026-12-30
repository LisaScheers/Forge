#!/usr/bin/env bash
# Compare two immutable flake revisions with the same evaluator and store.
set -euo pipefail
ref=${1:?flake URL}
out=${2:?new output directory}
mkdir "$out"
source_path=$(nix flake metadata --json "$ref" | jq -er .path)
nix-build "$source_path/.tack" -A _patched -o "$out/patched"
nix eval --json --option allow-import-from-derivation false "$ref#ciMatrix" > "$out/matrix"
for collection in checks packages modules apps devShells; do
  nix eval --json "$ref#$collection" --apply 'builtins.mapAttrs (_: builtins.attrNames)' > "$out/$collection.json"
done
nix eval --json "$ref#deploySystems" > "$out/deploySystems.json"
for collection in nixosConfigurations darwinConfigurations; do
  nix eval --json "$ref#$collection" --apply 'builtins.mapAttrs (_: h: let
    c = h.config;
    names = builtins.attrNames;
  in {
    inherit (c.networking) hostName;
    inherit (c.system) stateVersion;
    platform = h.pkgs.stdenv.hostPlatform.system;
    nix = c.nix.package.drvPath;
    users = names c.users.users;
    secrets = names c.age.secrets;
    services = names (c.systemd.services or c.launchd.daemons);
    mounts = names (c.fileSystems or {});
    kernel = c.boot.kernelPackages.kernel.drvPath or null;
    homes = builtins.mapAttrs (_: home: home.home.activationPackage.drvPath) (c.home-manager.users or {});
  })' > "$out/$collection.json"
done
jq -r '.include[].target' "$out/matrix" | while read -r target; do
  nix eval --raw "$ref#$target.drvPath" > "$out/$target"
done
