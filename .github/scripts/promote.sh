#!/usr/bin/env bash
set -euo pipefail

# The environment credential is the only permitted writer. Never fall back to
# the general workflow token or force a non-fast-forward.
: "${GH_TOKEN:?configure the protected forge-release environment}"
[[ $VALIDATION == success && $GITHUB_REF == refs/heads/main ]]
[[ $REVISION =~ ^[0-9a-f]{40}$ && $REVISION == "$GITHUB_SHA" ]]
repo="repos/$GITHUB_REPOSITORY/git"
main=$(gh api "$repo/ref/heads/main" --jq .object.sha)
[[ $main == "$REVISION" ]] || { echo "main moved during validation" >&2; exit 1; }
case "${BOOTSTRAP:-false}" in
  true) gh api --method POST "$repo/refs" -f ref=refs/heads/forge-release -f sha="$REVISION" ;;
  false) gh api --method PATCH "$repo/refs/heads/forge-release" -f sha="$REVISION" -F force=false ;;
  *) exit 2 ;;
esac
