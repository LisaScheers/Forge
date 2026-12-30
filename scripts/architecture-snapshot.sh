#!/usr/bin/env bash
# Compare two immutable flake revisions with the same evaluator and store.
set -euo pipefail
ref=${1:?flake URL}
out=${2:?new output directory}
mkdir "$out"
repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
source_path=$(nix flake metadata --json "$ref" | jq -er .path)
patched_expr=$repo_root/packages/tack-patched.nix
if [[ -f $source_path/packages/tack-patched.nix ]]; then
  patched_expr=$source_path/packages/tack-patched.nix
fi
nix-build "$patched_expr" --argstr tackDir "$source_path/.tack" -o "$out/patched"
nix eval --json --option allow-import-from-derivation false "$ref#ciMatrix" > "$out/matrix"
for collection in checks packages modules apps devShells; do
  nix eval --json "$ref#$collection" --apply 'builtins.mapAttrs (_: builtins.attrNames)' > "$out/$collection.json"
done
nix eval --json "$ref#deploySystems" > "$out/deploySystems.json"
# Compare package membership without losing duplicate names. Record only
# public declarations, never secret contents or environment values.
home='home: {
  activation = home.home.activationPackage.drvPath;
  state = home.home.stateVersion;
  packages = packages home.home.packages;
  files = names home.home.file;
  vars = names home.home.sessionVariables;
  mutable = names (home.forge.mutablePreferences or {});
  zed = home.programs.zed-editor.enable;
}'
inventory="let
  names = builtins.attrNames;
  sort = builtins.sort builtins.lessThan;
  packages = xs: sort (map (p: p.name or (builtins.baseNameOf p)) xs);
  homeInventory = $home;
in"
nix eval --json "$ref#homeConfigurations" --apply "$inventory builtins.mapAttrs (_: h: homeInventory h.config)" > "$out/homeConfigurations.json"
for collection in nixosConfigurations darwinConfigurations; do
  nix eval --json "$ref#$collection" --apply "$inventory "'builtins.mapAttrs (_: h: let
    c = h.config;
  in {
    inherit (c.networking) hostName;
    inherit (c.system) stateVersion;
    platform = h.pkgs.stdenv.hostPlatform.system;
    nix = c.nix.package.drvPath;
    users = names c.users.users;
    secrets = builtins.mapAttrs (_: v: { inherit (v) owner group mode path; }) (c.age.secrets or {});
    systemPackages = packages c.environment.systemPackages;
    networking = builtins.mapAttrs (_: sort) (c.networking.hosts or {});
    tcp = sort (c.networking.firewall.allowedTCPPorts or []);
    udp = sort (c.networking.firewall.allowedUDPPorts or []);
    nginx = names (c.services.nginx.virtualHosts or {});
    databases = sort (c.services.postgresql.ensureDatabases or []);
    pg = if (c.services.postgresql.enable or false) then c.services.postgresql.package.name else null;
    services = names (c.systemd.services or c.launchd.daemons);
    mounts = builtins.mapAttrs (_: v: { inherit (v) device fsType; options = sort v.options; }) (c.fileSystems or {});
    luks = builtins.mapAttrs (_: v: v.device) (c.boot.initrd.luks.devices or {});
    bootModules = sort (c.boot.initrd.availableKernelModules or []);
    kernelModules = sort (c.boot.kernelModules or []);
    kernel = c.boot.kernelPackages.kernel.drvPath or null;
    homes = builtins.mapAttrs (_: homeInventory) (c.home-manager.users or {});
  })' > "$out/$collection.json"
done
jq -r '.include[].target' "$out/matrix" | while read -r target; do
  nix eval --raw "$ref#$target.drvPath" > "$out/$target"
done
