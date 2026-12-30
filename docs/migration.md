# Forge migration plan

Baseline is `e6407e5`. Use Lix and run `bash scripts/architecture-snapshot.sh "git+file://$PWD?rev=$(git rev-parse e6407e5)" /tmp/before`, then repeat with the candidate SHA and a new directory. Compare regular files with `diff -ru` after excluding the patched source roots. The script records all native CI targets, public names and effective host relationships without reading secret values. Build derivations separately. A derivation path match proves identical build instructions, not successful activation.

## Before

```mermaid
flowchart LR
  T[Tack] --> F[flake-parts + import-tree]
  F --> P[Custom class profiles]
  P --> H[Four system constructors]
  P --> S[Three standalone home constructors]
  P --> I[Apple installers]
  H --> D[deploy-rs via operator SSH]
  H --> V[Vega local switch]
  M[main] --> U[Atlas timer]
  D --> A[Atlas]
  U --> A
  D --> N[Nook / Asterion]
  F --> CI[Matrix builds]
```

## Target and sequence

```mermaid
flowchart LR
  T[Tack + flake-parts + import-tree] --> F[Den hosts, users, homes and aspects]
  F --> H[Private hosts with base]
  H --> W[Vega and Asterion workstation homes]
  H --> B[Atlas and Nook server role]
  F --> L[Lyra local Darwin rebuild]
  W --> T2[dev-tools in Home Manager]
  L --> T3[dev-tools system-wide]
  F --> S[Standalone homes]
  T --> I[Apple installer modules]
  H --> V[Vega local switch]
  M[main SHA] --> CI[Full build matrix incl. VMs]
  CI --> G[Manual protected promotion]
  G --> R[Fast-forward forge-release]
  R --> C[Comin + Tack preparation]
  C --> N[Nook]
  C --> Q[Asterion confirmation]
  R --> U[Atlas guarded timer]
  U --> A[Atlas]
  D[Held manual recovery via deploy-rs] -.-> H
```

1. Record outputs, class exports, live image aliases, hardware, secret names and services. Keep the existing matrix and all script, VM, wiring, mutable preference and policy checks. Investigate every changed host or home derivation.
2. Separate manual promotion from validation. Test a local origin and Lix in an isolated VM before selecting Comin on Asterion and Nook. Require explicit opt-in, no testing branch, successful pre-evaluation materialization, safe rollback and exclusion with manual recovery. Never provision live automation from this worktree.
3. Move one host to Den, compare, then expand. Reuse the same class modules for the installer, tests and public exports. Keep Forge's package overlays and standalone package sets. Trace the resolved relationships. Reject changes to user settings, firmware or account ownership introduced by routing.
4. Keep Atlas on its existing timer unless the Comin tests also prove equivalent reboot deadlines, database holds, failure mail and recovery. Change its source to the same approved revisions. Recheck stale heads, concurrent attempts, recovery and timer behavior.
5. Before each operational step, retain a bootable generation and console access. Stop on any drift, missing input, failed validation or unknown health. Hold the pull service before manual recovery, restore the previous system and boot entries, and promote a validated forward revert. Database rollback requires the separate [Atlas procedure](atlas.md).

## Decisions

[Den migration](https://den.denful.dev/guides/from-flake-to-den/) and [home routing](https://den.denful.dev/guides/home-manager/) replace system and home assembly. They do not replace Tack, package definitions, hardware images or mutable application state. [Colmena](https://colmena.cli.rs/unstable/reference/cli.html) would add another operator-driven deploy path. Keep deploy-rs for that job. [Comin](https://github.com/nlewo/comin) polls without the workstation and supports manual confirmation. Its Linux executor sets a separate boot profile before switching and returns on failure. A post-deployment hook alone cannot veto a switch. Native confirmation and commit verification also do not prove successful CI. Release authorization must be independent of developers' Git signing keys.

## Implemented boundaries

- `den.hosts` is the only fleet registration. Host schema options make deploy-rs opt-in and describe SSH exceptions. Den constructs the systems and discovers integrated users. The user aspect is passed to the matching `den.homes` entry. Standalone evaluation keeps the original per-system package set and remains independent of the installed OS. The Apple installer stack stays outside the deployable fleet.
- Shared roles, class modules with configurable options and cross-platform settings belong in `den.aspects`. Examples include `server`, `workstation`, `nginx`, `forge-comin`, `matrix` and the backup reader and pull roles. Single-machine bindings stay in the host or user entity and ordinary flake-parts class modules. Den synthesizes empty registry entries for entities. The compatibility exports resolve the actual inline aspects instead.
- `modules/roles/server.nix` selects nginx and sets shared TLS, proxy, SSH and sudo policy. Trusted keys, firewall openings, monitoring targets and deployment mechanisms stay explicit on each server. The private `base` opts into agenix and networking. Lyra shares Lix and developer packages without selecting that role. Den's explicit class routing prevents a user's Darwin-capable aspect from also installing its packages on the host.
- The old custom profile types, individual system and standalone-home constructors and separate deploy host registry are gone. `modules/den/exports.nix` retains the public module names and direct source lookup. The network registry still owns addresses and SSH aliases. Packages, overlays, agenix readers, import-tree, hardware and CI routing remain feature-owned.
- `just diagram atlas`, `just diagram nook`, `just diagram vega`, `just diagram lyra`, `just diagram asterion` and `just diagram lisa@vega` (also Asterion and Nook) emit live Mermaid using Den capture and den-diagram. Each projection uses the entity's actual class. A capability graph shows selected roles. Use `just features nook` or `just features lisa-asterion home` for direct settings and hardware source files.
- `packages/tack-patched.nix` is the single declarative entry point for materializing Tack's patched trees across `just prepare`, `forge-prepare`, `scripts/deploy.sh`, `scripts/architecture-snapshot.sh` and CI. It avoids forcing `.tack`'s `_patched._nested` scan over unrelated private inputs on unauthenticated stores while `checks.tack-pins` verifies that no undeclared nested patched trees exist.
- Keep the small Comin patches ([executor.patch](../packages/forge-comin/executor.patch) and [metrics.patch](../packages/forge-comin/metrics.patch)) under review on every bump. `executor.patch` gates the immutable Git source before evaluation, roots pending candidates for Lix GC between build and manual confirmation, delegates Linux profile changes to the shared transaction, and lets failed deployments retry after restart instead of skipping them as already deployed. `metrics.patch` prunes deleted remote branches on fetch, clears stale fetch health after post-startup fetch or branch errors, and restores failed-deployment status metrics on Comin restart. Upstream's pre-deployment hook runs after evaluation, and its normal profile pruning is inappropriate for Forge's deploy-rs recovery generations. The protected release branch is mandatory even on manual-confirmation hosts. Both services root patched trees in `/var/lib/forge`. Lix's normal generation GC policy still applies.
- Atlas retains its tested mail, lock, maintenance and delayed reboot machinery. Replacing it today would require a parallel scheduler and mail integration around Comin. A future replacement must pass the same updater VM contract, including existing countdowns and interrupted recovery. No second poller is installed.
- See [releases and recovery](releases.md) for the trust model, input provisioning, staged rollout and per-host rollback. Verification details are in [the migration report](migration-results.md).
