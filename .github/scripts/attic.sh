#!/usr/bin/env bash
# Access exactly one public derivation. Never upload the runner's store or
# install a substituter for unrelated jobs, secrets, or system closures.
set -euo pipefail
umask 077
host=cache.bylisa.dev
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

case "$1" in
  pull)
    printf 'machine %s login github password %s\n' "$host" "${ATTIC_TOKEN:?}" > "$tmp/netrc"
    unset ATTIC_TOKEN
    nix-store --realise --option netrc-file "$tmp/netrc" \
      --option extra-trusted-public-keys "${ATTIC_PUBLIC_KEY:?}" \
      --option extra-substituters "https://$host/forge" "$2"
    ;;
  push)
    printf '%s' "${ATTIC_TOKEN:?}" > "$tmp/token"
    unset ATTIC_TOKEN
    mkdir "$tmp/attic"
    cat > "$tmp/attic/config.toml" <<CONFIG
[servers.atlas]
endpoint = "https://$host/"
token-file = "$tmp/token"
CONFIG
    XDG_CONFIG_HOME="$tmp" attic push --no-closure atlas:forge "$2"
    ;;
  *) exit 1 ;;
esac
