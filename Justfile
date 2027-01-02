set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments

# The existing age identity predates the sops-nix removal; keep its path.
age_identity := home_directory() / ".config/sops/age/keys.txt"

default:
    @just --list

# Format flake.nix, source modules and packages.
[group('flake')]
fmt:
    nix fmt -- flake.nix modules packages

# Run checks.lint (alejandra, deadnix, statix, shellcheck, ruff, actionlint)
# without modifying files.
[group('flake')]
lint:
    nix build --no-link ".#checks.$(nix eval --raw --impure --expr builtins.currentSystem).lint"

# Run flake checks for the current system.
[group('flake')]
check:
    nix flake check

# Run flake checks on all supported systems; requires matching builders.
[group('flake')]
check-all:
    nix flake check --all-systems

# Update the named pins, for example `just update tstack`; with no names,
# every pin that is not frozen moves.
[group('flake')]
update *pins:
    just tack update "$@"

# Run the pinned tack on .tack/pins.toml, for example `just tack freeze zed`.
# tack reads GitHub credentials from nix.conf's access-tokens.
[group('flake')]
tack *args:
    TACK_NIX_CONF_TOKENS=1 nix run .#tack -- "$@"

# Materialize and root patched trees in this checkout, including after GC.
[group('flake')]
prepare:
    nix-build packages/tack-patched.nix -o .tack/patched

# Show flake outputs.
[group('flake')]
tree:
    nix flake show

# Render a Den dependency graph as Mermaid, e.g. just diagram lisa@vega.
[group('flake')]
diagram entity:
    nix eval --raw ".#diagrams.\"$1\""

# List the files that bind a profile directly, for example `just features nook`
# or `just features lisa home`; profiles it imports, such as base, list under
# their own names.
[group('flake')]
features profile class="nixos":
    #!/usr/bin/env bash
    set -euo pipefail
    case "$2" in
      nixos|darwin|home) ;;
      *) echo 'Expected a profile name and nixos, darwin or home.' >&2; exit 2 ;;
    esac
    case "$1" in
      ''|*[!a-z0-9-]*) echo 'Expected a profile name and nixos, darwin or home.' >&2; exit 2 ;;
    esac
    files=$(nix eval --raw .#lib.profileFiles --apply "lookup: builtins.concatStringsSep \"\n\" (lookup \"$2\" \"$1\")")
    if [ -z "$files" ]; then
      echo "No file binds $2.$1." >&2
      exit 1
    fi
    printf '%s\n' "$files"

# Enter the development shell.
[group('flake')]
dev:
    nix develop --no-pure-eval

# Switch the local host: Vega builds here and applies in Apple Terminal; Asterion runs here.
[group('system')]
switch:
    #!/usr/bin/env bash
    set -euo pipefail
    case "$(uname -s):$(hostname -s)" in
      Darwin:vega)
        just prepare
        # Build here so failures show in this terminal; Apple Terminal then only activates.
        nix build --no-link "{{ justfile_directory() }}#darwinConfigurations.vega.system"
        open -b com.apple.Terminal "{{ justfile_directory() }}/scripts/switch-vega.command"
        ;;
      Linux:asterion)
        just prepare
        /run/wrappers/bin/sudo bash "{{ justfile_directory() }}/scripts/hold-comin.sh"
        /run/wrappers/bin/sudo nixos-rebuild switch --flake "path:{{ justfile_directory() }}#asterion"
        ;;
      *) echo 'just switch must run on Vega or Asterion.' >&2; exit 2 ;;
    esac

# Delete old generations and collect garbage in Apple Terminal.
[group('system')]
clean:
    /usr/bin/open -b com.apple.Terminal "{{ justfile_directory() }}/scripts/clean-vega.command"

# Apply Vega once to enable localhost SSH and its deployment key.
[group('system')]
vega-bootstrap: switch

# Build one host without activation; Nix may use configured remote builders.
[group('system')]
deploy-build host:
    #!/usr/bin/env bash
    set -euo pipefail
    target_system=$(bash scripts/deploy-system.sh "$1")
    just prepare
    nix build ".#checks.$target_system.\"$1\""

# Deploy one host in switch, dry, or test mode; Vega supports switch only.
[group('system')]
deploy host mode="switch":
    bash scripts/deploy.sh "$1" "$2"

# Deploy Atlas while keeping its updater paused for database maintenance.
[group('system')]
deploy-maintenance:
    bash scripts/deploy.sh atlas switch --maintenance

# For an existing installer use --phases disko,install,reboot; for passwords use --env-password.
# Repartition and install a host. Extra args go to nixos-anywhere.
[group('install')]
nixos-install target host *args:
    nix shell --inputs-from . nixpkgs#nixos-anywhere -c nixos-anywhere --flake ".#$2" --target-host "$1" "${@:3}"

# Import generated hardware into modules/hosts/<host>/hardware.nix before installation.
[group('install')]
hardware-config host source:
    bash scripts/import-hardware-config.sh "$1" "$2"

# Edit or create a secret; file paths are relative to modules/security/agenix.
[group('secrets')]
secret-edit file identity=age_identity:
    cd modules/security/agenix && RULES=./_secrets.nix agenix --edit "$1" --identity "$2"

# Re-encrypt secrets after changing recipients.nix.
[group('secrets')]
secret-rekey identity=age_identity:
    cd modules/security/agenix && RULES=./_secrets.nix agenix --rekey --identity "$1"

# Generate an age identity; age-keygen refuses to overwrite an existing key.
[group('secrets')]
age-keygen identity=age_identity:
    mkdir -p "$(dirname "$1")"
    age-keygen -o "$1"
    @echo "Add the public key to modules/security/agenix/pubkeys.nix and its rules to recipients.nix."
