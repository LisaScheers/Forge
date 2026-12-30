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
  F --> H[NixOS / Darwin + integrated Home Manager]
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
