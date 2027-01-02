# shellcheck shell=bash
# shellcheck disable=SC2154 # flake_host is bound by package.nix.
[[ $1 == --flake && $2 == *"#${flake_host}" ]]
source_url=${2%"#${flake_host}"}
forge-prepare "$source_url"
nix build --out-link /var/lib/forge/candidate "$source_url#nixosConfigurations.${flake_host}.config.system.build.toplevel"
forge-activate switch "$(readlink -e /var/lib/forge/candidate)"
