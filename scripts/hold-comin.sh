#!/usr/bin/env bash
# Run as root locally or via ssh before a manual switch or test.
set -euo pipefail
if [[ -f /var/lib/forge/enable-comin ]]; then
  # The executor checks this marker under the same lock before every switch.
  flock -n /run/forge-activation.lock touch /var/lib/forge/hold
  systemctl stop comin
  echo "Automatic activation held until you reconcile the release and remove /var/lib/forge/hold." >&2
fi
