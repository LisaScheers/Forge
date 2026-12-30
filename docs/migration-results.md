# Forge migration verification

See the [Den layout and Lyra follow-up](#den-layout-and-lyra) for the five-host fleet. The original migration below covered four hosts.

The comparison uses baseline `e6407e5` and implementation `980b3bd` on Lix 2.96.0. No switch, push, production operation, secret decryption or live release was performed. Activations and service failures below refer to disposable VMs.

**12 of 13 matrix targets built.** The only missing output was the Asterion system. The associated deploy-rs checks also require its private factory calibration. The standalone home, both installers, the GPU boot image, and the general ARM Linux checks passed. The full gate is still closed.

## Reproduce the comparison

Run from the migration worktree with the pinned inputs available. Use a new directory for each snapshot. The patched links are GC roots. Keep them through the comparison.

```bash
dir=$(mktemp -d)
for revision in e6407e5 980b3bd; do
  bash scripts/architecture-snapshot.sh "git+file://$PWD?rev=$(git rev-parse "$revision")" "$dir/$revision"
done
cmp "$dir/e6407e5/matrix" "$dir/980b3bd/matrix"
for collection in nixosConfigurations darwinConfigurations homeConfigurations checks modules; do
  diff -u <(jq -S . "$dir/e6407e5/$collection.json") <(jq -S . "$dir/980b3bd/$collection.json")
done
```

All 13 CI targets evaluated at both revisions. The matrix was byte-identical with import from derivation disabled. Original public module, package, app, dev shell, check and deploy target names remain present. Check counts went from 34 to 35 on Darwin, 38 to 39 on ARM Linux and 52 to 56 on x86 Linux. The additions are the fleet assertions on every platform and three x86 VM tests.

| System | Declared secrets | Integrated homes | Effective changes in the inventory |
| --- | ---: | --- | --- |
| Vega | 6 | Lisa | Lisa's activation derivation |
| Asterion | 0 | Lisa | Comin service and package, Lisa's activation derivation |
| Nook | 13 | Lisa, Codex | Comin service and package, Lisa's activation derivation. Codex unchanged |
| Atlas | 18 | None | No inventory difference. The existing updater's implementation and source branch changed |

Secret names, owners, groups, modes and paths matched. So did users, state versions, Lix and kernel derivations, filesystem devices and options, LUKS devices, kernel module inventories, network host mappings, open TCP and UDP port lists, virtual host names, PostgreSQL version and managed database names. Each integrated and standalone home kept its own package-name multiset, managed file names, session variable names, Zed selection and mutable preference targets. All 11 Vega targets remain. These comparisons do not verify secret contents, application data or hardware operation.

### Derivation comparison

The table gives the first ten characters of each store derivation hash. The snapshot contains the full paths.

| CI target | Baseline | Migration |
| --- | --- | --- |
| Asterion | `a0d80assng` | `a0ivxx25fb` |
| Atlas | `n8k80nk0pr` | `233fwj42qm` |
| Nook | `mv0yxbfrdn` | `l1l30ardk5` |
| Vega | `gqamkwzi1c` | `s06ki3s7pg` |
| Lisa on Asterion | `2ygzd1g8b0` | `hzxa2gd24m` |
| Lisa on Nook | `hv84b6bg5w` | `vzj3qr07vp` |
| Lisa on Vega | `zi3v6qbkcp` | `pdgqdmg9mw` |
| Asterion ISO | `bg8ak42x60` | `nlasz38pk6` |
| Asterion tethered | `06sfhb45vw` | `w1lhi4sgjc` |
| Darwin checks | `56va6wh60i` | `wvgpvv2d94` |
| ARM Linux checks | `rpv4dgaa5a` | `bdsf9jyhbz` |
| x86 Linux checks | `phi1a2i8gc` | `d5yassv3fz` |
| x86 VM suite | `23iqfn7g51` | `sc7h20qj2g` |

The initial Vega pilot compared both constructors from the same source. The integrated home matched. The Darwin system differed in package ordering, including the position of darwin-rebuild. Subsequent comparisons inspected differing derivation inputs and selected evaluated values. Forge embeds its flake source path in nixd settings used by the editors. Even documentation-only changes can change Lisa's home and dependent system paths. Other differences include merged list order, service restart triggers, Comin and its preparation and recovery programs, Asterion's retained font input, Atlas's revision file, and the installer's boot metadata. The tethered installer originally matched exactly at `b299a0d`. Both images now include the m1n1 derivation with the host fixture compiler fix described below. No claim of binary equivalence is made for different derivations.

The implementation comparison predates this report. Repeating the snapshot at a later commit can change the hashes through the embedded source and revision even when the effective inventories match.

## Verification scope

- `just lint`, `just check` and native Darwin builds passed, including deploy-rs checks, agent policy, retired settings, mutable preferences, source ownership, CI routing and 93 script tests. The Linux x86 CI checks, KVM suite, Atlas, Nook, their deploy checks and Nook's standalone home passed. The Matrix storage VM used its own disk identity and recovered uploaded media after reboot. The bridge VM used its own administrator and Atlas's permissions were checked separately.
- Two Comin VMs exercised the pinned executor and Lix with an isolated Git origin, tiny flake, synthetic switch programs and real profile changes. They rejected unpromoted main and testing heads, tested opt-in and confirmation, missed two releases while stopped, collected the fixture's patched path, caught up directly to the latest release, checked actual Prometheus health, and exercised lock contention, build failure, failed activation, service loss despite exit zero, rollback and repair.
- A separate GRUB-booted NixOS VM used real system specialisations. A failing systemd unit forced a failed switch. The VM verified the previous profile and runtime, the persistent hold, runtime recovery after an additional boot loader failure, and a successful reviewed repair. A failed boot loader change still requires inspection before reboot.
- The Atlas VM used real Git and Lix with a controlled rebuild command, temporary origin and local SMTP fixture. It exercised the persistent PostgreSQL marker across power-off and startup, lock exclusion, wrong origin, unpromoted and older revisions, exact commit selection, mail errors, retry and unchanged reboot deadline. The evaluated Atlas revision file matched the pinned commit.
- All three real Tack patched outputs passed a local fixed-output rebuild with `nix-build .tack -A _patched --check --no-out-link`. An empty alternate store could evaluate the matrix with builders and import from derivation disabled. Direct patched input access initially failed, then succeeded after copying those three verified outputs. GC testing used the disposable VM fixture. No collection ran on a real host.
- The promotion tests used a fake GitHub CLI. Missing credentials, an invalid ref or SHA, a moved main, and failed, cancelled or skipped validation prevented writes. Both initial creation and non-forced update were checked. No external ruleset, environment approval, GitHub-hosted run, notification destination or deployment was exercised.

The unchanged baseline m1n1 package failed in host-side C tests with Clang 23.1.7. Its synthetic snippets assign globals without including their readers, causing `-Wunused-but-set-global` errors. Only the test fixture's `cc` now uses Clang 22.1.8 from the same Nixpkgs. The m1n1 source, production compiler, `-Werror` flags and pytest invocation were preserved. Upstream reported 495 passed and 19 skipped. Recheck this compatibility setting when updating m1n1.

Repository lint passed. A separate `git diff --check e6407e5..980b3bd` flags the leading diff marker before Go tabs and blank context lines in `packages/forge-comin/executor.patch`. Those spaces are part of the unified diff. The patch applied and built in both Linux environments.

## Rollout blockers

The full Asterion build and associated deploy-rs checks require the missing private fixed-output calibration archive. Its fixed-output build failed. The derivation graphs of the standalone home, both installers and general ARM checks exclude it. The documented Vega backup and the required store path were unavailable. No substitute was used. The production gate must remain closed until the complete build passes. See [Asterion recovery](asterion.md) and [release prerequisites](releases.md) for private inputs and protected environments.

Keep the old Atlas updater held before merging. Provision and test the release protections and notifications before opting in any machine. Rehearse rollback and verify hardware, user sessions, database health and client access at each stage. The [rollout and recovery guide](releases.md) lists the order and holds.

## Den layout and Lyra

Run the snapshot command above with `a4c5355` and `095ac46` to compare the
layout change. All 13 existing matrix entries remained intact. The only new
entry builds `darwinConfigurations.lyra.system` and its closure check on
`macos-15`. All 14 targets evaluated. No public module or check disappeared.
The deploy-rs target list, package exports, apps and shells matched.

The four existing systems and three standalone homes had the same inventory
apart from Lisa's activation derivations. In particular, package membership,
managed file names, mutable preferences, services, account names, secret
metadata, storage, hardware and networking matched. The comparison sorts
package names. Atlas's system path has the same derivation references but
`forge-postgresql-restore` and `ak` moved in its output ordering. Both
installer derivations and the complete x86 VM suite matched exactly.

The closure build at `a240c44` passed for Vega, Lyra, Atlas, Nook, all three
standalone homes and the deploy-rs checks for Vega, Atlas and Nook. The only
subsequent Nix edit removed an unused function argument from Nook's account
module. Compared with `a4c5355`, the rendered server probes, reporting hooks
and selected SSH, sudo and proxy settings at `5702145` were byte-identical.
`just lint`, `just check`, the 93 script tests, fleet and agent policies,
mutable preferences, agenix rules, Nook wiring, Matrix and backup schedules
passed. The builder reused successful VM results for both Comin modes,
activation recovery, Atlas updates and session backup.

Lyra assumes Apple Silicon and sets the hostname to `lyra`. It shares nine
CLI tools with the workstation homes and manages no user. Verify the work
Mac's architecture and device policy before any [local switch](releases.md#lyra).
No physical system was activated. The full Asterion closure and its deploy-rs
checks still need the private calibration archive.
