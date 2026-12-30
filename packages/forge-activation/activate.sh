# shellcheck shell=bash
operation=$1
candidate=$2
state=/var/lib/forge
profile=/nix/var/nix/profiles/system
exec 9>/run/forge-activation.lock
flock -n 9 || { echo "Deployment in progress" >&2; exit 1; }
# shellcheck disable=SC2154 # Bound by the package, never supplied by a caller.
[[ $require_opt_in == no || -f $state/enable-comin ]]
# shellcheck disable=SC2154 # Bound by the package, never supplied by a caller.
for marker in "$state/hold" /run/forge-manual "${extra_hold_paths[@]}"; do
  [[ ! -e $marker ]] || {
    echo "Automatic activation held by $marker" >&2
    exit 1
  }
done
# An inhibitor can change switch to boot. Require operator review instead
# of installing an untested boot default.
[[ $operation == switch && -x $candidate/bin/switch-to-configuration ]]
previous=$(readlink -e /run/current-system)
previous_profile=$(readlink -e "$profile")
# deploy-rs wraps the closure. Compare the activation program in that case.
[[ $previous_profile/bin/switch-to-configuration -ef $previous/bin/switch-to-configuration ]] || {
  echo "Running system and system profile disagree. Recover manually." >&2
  exit 1
}
if [[ $previous == "$candidate" ]]; then exit 0; fi
# A working SSH session alone misses application outages. Preserve services
# that were active on this host. Planned removals need a manual cutover.
active=()
for unit in sshd nginx postgresql authentik authentik-worker; do
  if systemctl is-active --quiet "$unit.service"; then active+=("$unit"); fi
done
healthy() {
  local unit
  [[ /run/current-system -ef $candidate && $profile -ef $candidate ]] || return 1
  for unit in "${active[@]}"; do
    systemctl is-active --quiet "$unit.service" || {
      echo "$unit failed after switching" >&2
      return 1
    }
  done
}
# Survives power loss, an interrupted switch and a failed rollback.
touch "$state/hold"
nix-env --profile "$profile" --set "$candidate"
if "$candidate/bin/switch-to-configuration" switch && healthy; then
  rm "$state/hold"
  exit 0
fi
echo "Activation failed. Restoring $previous and leaving automatic activation held." >&2
nix-env --profile "$profile" --set "$previous_profile"
if ! "$previous/bin/switch-to-configuration" switch; then
  echo "Rollback switch failed. Verify the boot loader before rebooting." >&2
  # The boot loader is updated before services. If that failed, recover
  # the running system independently without trying to write /boot again.
  if [[ ! /run/current-system -ef $previous ]]; then
    "$previous/bin/switch-to-configuration" test
  fi
fi
exit 1
