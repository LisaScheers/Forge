# shellcheck shell=bash
# Metadata fetches the exact commit without forcing its outputs. Keep the
# indirect GC roots across the subsequent evaluation and replace on each run.
source_path=$(nix flake metadata --json --no-write-lock-file "$1" | jq -er .path)
nix-build "$source_path/.tack" -A _patched -o /var/lib/forge/patched
