#!/bin/bash
# just switch builds Vega first; this window only activates it. It never exits on
# failure, so errors stay on screen.
set -uo pipefail

# Terminal opens .command files in the home directory, not the checkout.
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"

if [[ "$(/usr/bin/uname -s)" != Darwin || "$(/bin/hostname -s)" != vega ]]; then
  echo 'This command switches Vega and must run on Vega.' >&2
elif ! cd -- "$repo_root"; then
  printf 'Cannot enter %s.\n' "$repo_root" >&2
else
  printf 'Switching Vega from %s\n' "$repo_root"
  printf '%s\n' 'If macOS blocks app updates, enable Terminal in System Settings > Privacy & Security > App Management, then run just switch again.'

  if /usr/bin/sudo /run/current-system/sw/bin/darwin-rebuild switch --flake "$repo_root#vega"; then
    echo 'Vega switched successfully.'
  else
    command_status=$?
    printf 'Vega switch failed (exit %s). See the output above.\n' "$command_status" >&2
  fi
fi

# Keep the window open as a usable shell.
exec "${SHELL:-/bin/zsh}" -l
