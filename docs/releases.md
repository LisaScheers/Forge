# Forge releases and recovery

**Do not merge the migration until Atlas's old updater is held.** Its installed generation still follows `main`. A push can activate the change before any new GitHub protection takes effect. Treat promotion, opting in, restarting automation, confirmation, switching, rebooting and removing holds as deployment actions requiring approval.

| Host | Ordinary operation | Hold or fallback |
| --- | --- | --- |
| Vega | Local `just switch` with confirmation in Apple Terminal | Keep the prior Darwin generation |
| Asterion | Comin polls every five minutes and builds the latest release. Root confirms the switch. | Persistent hold and local switch or deploy-rs |
| Nook | Comin switches a promoted release without a second approval on the machine | Persistent hold and deploy-rs |
| Atlas | Guarded timer checks the same branch every 3,000 seconds | Persistent database marker, timer pause and deploy-rs |

The servers pull independently of Vega, the AI SSH agent and 1Password. A sleeping host can skip intermediate releases. Each release must support upgrades from the last installed generation. Stage schema changes with compatible intermediate versions and confirm every affected host before releasing a dependent change.

## Lyra

Lyra is a future work Mac. Its [host declaration](../modules/hosts/lyra/default.nix)
sets `active = false`. There is no routine closure build, promotion job or
deploy-rs target for Lyra. The fleet check still verifies its isolation.

When the Mac is available, remove `active = false` to restore the native
CI build. This leaves activation manual. Confirm the architecture,
permission to manage the Nix daemon and the hostname `lyra` before the first
switch. The system uses Lix and installs Just, Alejandra, nil, ripgrep, tree,
pnpm, Node.js 24, oxlint and oxfmt. It leaves local users and their dotfiles
alone. It has no Forge SSH identity, private builder, Home Manager user,
agenix secrets or pull service.

Build from a reviewed checkout with `just prepare` and
`nix build --no-link .#darwinConfigurations.lyra.system`. `just prepare` builds
`packages/tack-patched.nix` without scanning unrelated private inputs, so it
works unauthenticated on a fresh store. Inspect the selection
with `just diagram lyra` and `just features dev-tools darwin`. The build
requires no macOS short username. For an existing nix-darwin installation,
record the current generation with `darwin-rebuild --list-generations`.
Only with explicit approval on the work Mac, run
`sudo darwin-rebuild switch --flake .#lyra` locally. Check the hostname,
`nix --version`, `node --version` and access to the existing account.
Use `sudo darwin-rebuild --switch-generation N` to restore the prior generation
with approval. On a first installation, preserve the pre-install configuration
and recovery path before introducing nix-darwin. The Vega-specific Terminal
launcher and deploy-rs recipes do not apply to Lyra.

## Trust boundary and initial setup

1. Protect `main` and review all changes to the workflows, matrix, installer inputs and deployment code. Set up [GitHub environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments) **before dispatch**. For `forge-release`, allow only the protected `main` branch, require an independent reviewer, prevent self-review and disable administrator bypass. Put `FORGE_PROMOTION_TOKEN` only there. Use a dedicated automation identity with repository contents write permission limited to Forge. The ordinary workflow token has read access. Never expose the writer to builds.
2. Use [branch rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets) on the exact `forge-release` branch. Restrict creation and updates to that writer. A separate rule without bypass must prohibit deletion and force pushes, including by the writer. Exclude the writer from changing main and workflows. Verify ordinary maintainers, Actions and automated dependency PRs cannot move the ref. If these controls are unavailable or unverified, leave pulls disabled. The hosts trust this ref over HTTPS. They do not query Actions for independent proof.
3. Keep the existing read-only `FLAKE_INPUTS_TOKEN` scoped to the private font input. Separately protect `asterion-build` with required review and no self-approval or bypass. Only approve code trusted with the archive, including its inputs and build scripts. Restrict refs to the trusted branches that need it. Never approve untrusted PRs. Keep `public-build` free of secrets. Supply `ASTERION_CALIBRATION_BASE64` only in `asterion-build` from the exact [two-file archive](asterion.md). Check it fits the environment secret limit. **Promote Forge** forwards `ASTERION_CALIBRATION_BASE64` explicitly by name (not `secrets: inherit`) to `build-configurations.yml`, and `build-configurations.yml` requests `asterion-build` only when `inputs.revision` is empty or matches `github.sha`, failing closed if an unreviewed alternate revision (such as `update-flake-lock` running under `refs/heads/main`) tries to build Asterion. The ephemeral ARM runner imports the decoded tar with its original basename. The fixed-output derivation requires the pinned SHA-256. A missing, incorrect or inaccessible input must fail the full job. Never upload that store or cache its contents publicly.
4. Verify all controls on a disposable repository or isolated staging ref with no live consumers. Test rejected approvals, missing inputs, failed jobs, branch writes by other identities and force-push denial. The repository code cannot provision or attest these external protections.

The public Forge remote requires no repository credential. For a future private origin use Comin's file-based access token or read-only deploy key from agenix, scoped to the reading host, with pinned SSH host keys for SSH. Never put tokens in URLs or Nix strings. Asterion needs its calibration and private font source seeded before unattended builds. The installed generation retains both. A different private pin or an empty replacement store requires fresh authorized input access. Provision a host key and scoped agenix rule before adding any secret to Asterion. Comin ignores user Nix configuration and uses the system Lix configuration.

[Comin](https://github.com/nlewo/comin) supports SSH allowed signers and GPG keys. Forge history includes multiple signature types and unsigned commits. A valid commit signature alone conveys neither matrix success nor authorization to release. This migration uses the protected ref as the trust anchor. Enforce tip verification only after establishing a signer policy for all promoted commits and testing rotation, revocation and offline recovery. A compromised writer or bypass of the branch rules remains a deployment risk.

## Promote one commit

Dispatch **Promote Forge** on main with the full current main SHA. Use `bootstrap` only for first creation, with consumers disabled. The workflow rebuilds that SHA through the full native matrix. Review those exact results, including the VM jobs, then approve the protected environment. The script rechecks main and uses a [non-forced ref update](https://docs.github.com/en/rest/git/refs). A changed main, failed validation or missing credential blocks the write. A subsequent main push does not authorize that newer commit. A rejected or cancelled review leaves the release unchanged. All approved consumers share this ref, so hold later rings **before** promotion when staging a risky change.

## First rollout

1. **Before merging**, on Atlas verify current backups, boot entries and console access. Create the [PostgreSQL maintenance marker](atlas.md#maintenance-and-postgresql), stop the old timer, wait for the oneshot to exit, and inspect the reboot timer. Do not interrupt an active switch. Keep the marker across reboots. Protect the release path as above.
2. After an approved merge, validate and bootstrap the main SHA. Keep the old bootable generations on all machines. Rehearse a local Vega build and switch only with approval. Inspect the terminal result, settings and application versions.
3. **Asterion first.** Bootstrap the approved checkout manually on the laptop, or use the checked deploy-rs recipe. Confirm local firmware, private inputs, networking, home activation, and a working prior boot entry. With a separate opt-in approval, run the commands below. Inspect the proposed commit and output in `sudo comin status` and `sudo comin confirmation show`. Confirm only when the intended release is pending with `sudo comin confirmation accept --for deploy`. Recheck status. If it changed during inspection, leave it pending. Offline test by holding the service across later releases and starting it again. A new kernel, firmware, Mesa or driver may still need a separately approved reboot.
4. **Nook next.** Manually bootstrap the same approved checkout. Configure an Uptime Kuma push monitor and add its `comin` token to Nook's existing encrypted probe map through the normal secret workflow. Confirm monitoring before opting in. Check DNS, TLS, proxies, backups, Home Manager and Codex from a separate session. The next release can switch immediately after polling.
5. **Atlas last.** Keep the maintenance marker while running `just deploy-maintenance` from a clean checkout matching both remote heads. Confirm the new unit, branch, revision file, database, Authentik, nginx, mail, backup status and reboot timer. Verify the updater checkout is clean, points at Forge and is an ancestor of the release. Only then authorize removal of the maintenance marker and restart the timer. Verify its next successful run and Kuma heartbeat. Never start Comin here.

On either Comin machine the first local opt-in is explicit. No service starts from the new generation alone. Do not create the marker while a recovery hold exists.

```sh
sudo touch /var/lib/forge/enable-comin
sudo systemctl start comin
sudo comin status
sudo journalctl -u comin -n 80
curl -fsS http://127.0.0.1:4243/metrics | grep '^comin_'
```

Metrics are loopback-only and gRPC is root-only. Comin roots pending built candidates at `/var/lib/forge/candidate` and `/nix/var/nix/gcroots/comin-last-built` so Lix garbage collection between build and manual confirmation retains them, and retries a failed commit after restart instead of treating it as already deployed. Nook reports post-startup fetch outages, deleted or diverged `forge-release` branch errors, evaluation, build, deployment (including persisted failed deployments across Comin restarts), suspension and endpoint failures through the existing timer when a non-empty string `comin` token is present (reading `UPTIME_KUMA_TOKENS_FILE` or falling back to the configured agenix secret path). Asterion sends build and deployment notices to logged-in terminals. Check the journal for evaluation failures. No application session or SSH agent is needed for pulling.

## Stop, recover and resume

**Asterion and Nook.** Run `sudo bash scripts/hold-comin.sh` on the host. A busy lock means an activation is in flight. Wait for it to finish and recheck both pointers. The checked deploy-rs switch and test routes and Asterion's local switch take the hold automatically. A dry run does not take it. Never race a manual switch with an unmanaged direct deploy-rs invocation. For extended disablement stop Comin under the hold and remove `enable-comin`. A manual switch leaves the hold in place until reconciliation.

**Atlas.** Follow the [Atlas runbook](atlas.md). A scheduled reboot blocks manual deployment. New automatic updates preserve the existing countdown. Prefer finishing that reboot over cancelling it. Check `/run/forge-manual` if an SSH interruption left the manual lock. Remove an abandoned lock directory only after proving both deployment paths idle. `/var/lib/postgresql/.forge-maintenance` is checked both as a unit condition and under the updater/activation lock right before switching, so creating it during an in-flight build aborts activation without leaving `/var/lib/forge/hold`. An automatic activation failure retains `/var/lib/forge/hold` in addition to any database marker. Recover the database separately when required.

**All Linux hosts.** Compare `readlink -e /run/current-system`, `readlink -e /nix/var/nix/profiles/system`, `sudo nix-env -p /nix/var/nix/profiles/system --list-generations` and `systemctl --failed`. A deploy-rs wrapper may differ in path, but its activation executable must resolve to the same file. On a failed automatic switch Forge attempts to restore the previous profile and re-run its switch. If the rollback switch fails before updating the running generation, Forge retries the previous generation in NixOS test mode to recover services without writing boot entries. The hold stays in place. Check and repair boot entries before any reboot. Interruption, failed rollback or a profile mismatch needs operator inspection. Boot a known-good menu entry using the console if necessary. After approval, select the verified generation and reapply it, for example:

```sh
sudo nix-env -p /nix/var/nix/profiles/system --switch-generation "$GOOD_GENERATION"
sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch
```

Verify both pointers, boot entries, service health, client access and data before clearing holds. Deploy a tested forward revert via normal promotion. Never rewind the release branch. Compare the installed system with that release. After fresh authorization remove only the relevant hold and start Comin or the Atlas timer. If the restored generation predates this migration, keep Atlas's database marker in place because its old updater follows main.

**Vega.** Retain the previous generation until verification. Use `darwin-rebuild --list-generations` and the installed version's `darwin-rebuild --switch-generation N` from Apple Terminal with sudo for the chosen generation. Recheck the integrated home. Do not use `just clean` during recovery.

**Applications.** Before switching, save work and close applications that write settings on exit. The mutable preference merger retires previously managed keys and preserves unrelated user values. Inspect agent drift and the Home Manager activation log after switching. A profile change does not replace running executables. Fully quit and reopen affected applications including background helpers. Compare their About versions with the selected packages. On Linux inspect `readlink /proc/PID/exe`, on macOS inspect `lsof -a -p PID -d txt` and the bundle in `/Applications/Nix Apps`. Restart only the affected supervised service after checking it is safe. A rollback of system files cannot undo database writes, app migrations or user edits.
