#!/usr/bin/env bash
# The public matrix still evaluates the offline system and each deploy-rs check.
# A separate main-only dispatch is the sole path to a private closure build.
set -euo pipefail

target='nixosConfigurations."asterion".config.system.build.toplevel'
case "$PRIVATE_ASTERION" in
  true) [[ "$GITHUB_REF" == refs/heads/main && "$GITHUB_EVENT_NAME" == workflow_dispatch ]] || exit 1 ;;
  false) ;;
  *) exit 1 ;;
esac
# Only the two Vega closures consume Zed. Keep independent checks running in
# parallel, and emit no Vega matrix on a private Asterion dispatch.
jq -er --arg host "$target" --argjson private "$PRIVATE_ASTERION" '
  def vega: .target == "darwinConfigurations.\"vega\".system"
         or .target == "homeConfigurations.\"lisa@vega\".activationPackage";
  [.include[] | select(.target == $host)] as $device |
  if ($device | length) != 1 then error("Expected one Asterion system")
  elif $private then {include: [$device[0] + {mode:"private"}]}
  else .include |= map(.mode = (if .target == $host then "evaluate" else "build" end))
  end |
  (.include | map(select(vega))) as $vega |
  "configurations=" + ({include: [.include[] | select(vega | not)]} | tojson),
  (if $vega == [] then empty else "vega=" + ({include: $vega} | tojson) end)
'
