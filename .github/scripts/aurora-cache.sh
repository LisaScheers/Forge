#!/usr/bin/env bash
# Export only the application. Resolve its runtime references
# through the runner's trusted substituters instead of caching the closure.
set -euo pipefail
dir="${RUNNER_TEMP:?}/aurora"
[[ "${EXPECTED:?}" =~ ^/nix/store/[a-z0-9]{32}-aurora-viewer-[^/[:space:]]+$ ]] || exit 1

case "$1" in
  export)
    mkdir "$dir"
    nix-store --query --references "$EXPECTED" > "$dir/refs"
    nix-store --export "$EXPECTED" > "$dir/viewer.export"
    digest=$(nix hash path "$dir")
    echo "$EXPECTED $digest" > "$dir.sha256"
    ;;
  restore)
    if [[ ! -s "$dir/viewer.export" || ! -f "$dir/refs" || ! -s "$dir.sha256" ]] ||
       ! digest=$(nix hash path "$dir") || [[ "$(<"$dir.sha256")" != "$EXPECTED $digest" ]]; then
      echo "Ignoring missing or corrupt Aurora cache entry"
      exit 0
    fi
    while IFS= read -r ref; do
      [[ "$ref" =~ ^/nix/store/[a-z0-9]{32}-[^/[:space:]]+$ ]] || exit 1
      nix-store --realise "$ref" || { echo "Missing Aurora reference, building from source"; exit 0; }
    done < "$dir/refs"
    imported=$(nix-store --import < "$dir/viewer.export")
    [[ "$imported" == "$EXPECTED" ]] || { echo "Unexpected Aurora import" >&2; exit 1; }
    ;;
  *) exit 1 ;;
esac
