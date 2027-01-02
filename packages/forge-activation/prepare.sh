# shellcheck shell=bash
# Metadata fetches the exact commit without forcing its outputs. Keep the
# indirect GC roots across the subsequent evaluation and replace on each run.
source_path=$(nix flake metadata --json --no-write-lock-file "$1" | jq -er .path)
# shellcheck disable=SC2154 # tack_patched is bound by package.nix.
patched_expr=$tack_patched
if [[ -f $source_path/packages/tack-patched.nix ]]; then
  patched_expr=$source_path/packages/tack-patched.nix
fi
nix-build "$patched_expr" --argstr tackDir "$source_path/.tack" -o /var/lib/forge/patched
