#!/usr/bin/env bash
# Export one application. Realise its references via trusted substituters
# instead of publishing an SDK, build inputs or the runner's store.
set -euo pipefail
[[ "${EXPECTED:?}" =~ ^/nix/store/[a-z0-9]{32}-([^/[:space:]]+)$ ]] || exit 1
case "${BASH_REMATCH[1]}" in
  aurora-viewer-*) app=aurora ;;
  zed-editor-deps-*) exit 1 ;;
  zed-editor-*) app=zed-app ;;
  *) exit 1 ;;
esac
dir="${RUNNER_TEMP:?}/$app"

# A cache miss can fall back to source. The artifact between jobs is required.
miss() {
  echo "$app export missing or unusable" >&2
  if [[ "$1" == restore ]]; then exit 0; fi
  exit 1
}

case "$1" in
  export)
    mkdir "$dir"
    nix-store --query --references "$EXPECTED" > "$dir/refs"
    nix-store --export "$EXPECTED" > "$dir/app.export"
    digest=$(nix hash path "$dir")
    echo "$EXPECTED $digest" > "$dir.sha256"
    ;;
  restore|import)
    if [[ ! -s "$dir/app.export" || ! -f "$dir/refs" || ! -s "$dir.sha256" ]] ||
       ! digest=$(nix hash path "$dir") || [[ "$(<"$dir.sha256")" != "$EXPECTED $digest" ]]; then
      miss "$1"
    fi
    while IFS= read -r ref; do
      [[ "$ref" =~ ^/nix/store/[a-z0-9]{32}-[^/[:space:]]+$ ]] || exit 1
      nix-store --realise "$ref" || miss "$1"
    done < "$dir/refs"
    imported=$(nix-store --import < "$dir/app.export")
    [[ "$imported" == "$EXPECTED" ]] || { echo "Unexpected $app import" >&2; exit 1; }
    ;;
  *) exit 1 ;;
esac
