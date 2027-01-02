# Forge

## About

Forge manages Atlas and Nook (servers), Asterion (offline Asahi test device) and Vega
(personal Mac). Lyra is a future work Mac and is currently inactive.
Altair has been retired.

[Asterion](docs/asterion.md) is the installed Asahi configuration for the
16-inch M3 Pro MacBook Pro, with a dedicated live installer image. Installation is
manual; it is not part of the server deployment or automatic update paths.
Encrypted boot, the native Niri/Noctalia desktop, GPU acceleration and protected
speaker playback are verified on the installed system.

## Architecture

Every Nix file under `modules/` is a top-level flake-parts module, loaded by
[import-tree](https://github.com/denful/import-tree). A feature can contribute
system settings, home settings, packages, checks, and inputs together.

[Den](https://den.denful.dev/) builds the fleet. Each host's
`modules/hosts/<host>/default.nix` declares a Den host, its hardware imports,
the reusable capabilities it selects, its users and deployment overrides.
Each user's aspect supplies both integrated and standalone Home Manager.
Lisa shares her shell, editors and tools across three homes. Vega and Asterion
also select `workstation` for Java, Ghostty, Zed and 1Password, plus their SSH keys.
Vega keeps these CLI tools in Lisa's home and GUI apps in
`/Applications/Nix Apps`. Nook's Codex account has its own restricted
integrated home. Atlas and Nook share the `server` role for headless SSH,
sudo and nginx policy. Atlas has no Home Manager users.

[Lyra](docs/releases.md#lyra) selects only `lix` and `dev-tools`. Its Apple
Silicon configuration installs the same development CLI tools system-wide
that Vega and Asterion select through Home Manager. It manages no account,
personal network, credentials or remote builders.

Read the [migration and diagrams](docs/migration.md), [release and recovery
guide](docs/releases.md), [agent configuration](docs/agents.md) and
[AI gateway map](docs/ai-usage.md#where-the-pieces-live).

The layout follows the feature-oriented structure in Rose's and Esmee's
configurations and [Vimjoyer's examples](https://vimjoyer.com/nix/):

| Directory | Contents |
| --- | --- |
| `modules/den/` | Den integration, schemas, Home Manager routing, diagrams and compatibility exports |
| `modules/flake/` | Inputs, package sets, overlays and source helpers |
| `modules/hosts/<host>/` | Composition, machine settings, local hardware and disks |
| `modules/users/` | Shared user settings, per-machine homes and restricted service accounts |
| `modules/roles/` | Compositions for the private fleet (`base`), interactive homes (`workstation`) and headless hosts (`server`) |
| `modules/system/` | Lix, networking and macOS integration |
| `modules/deployment/` | Comin, guarded Atlas updater, deploy-rs and deployment tests |
| `modules/checks/` | Fleet invariants, CI routing, lint and script tests |
| `modules/shell/` | Git, Bash, Zsh, Nushell, prompts, direnv, package lookup |
| `modules/development/` | Editors, AI tools, development shell, local helpers; vendored pstack skills under `ai-skills/pstack/` |
| `modules/desktop/` | Terminal, theme, fonts, desktop settings and mutable preferences |
| `modules/services/<feature>/` | Related server, authentication, proxy, or collector pieces |
| `modules/security/` | Agenix, SSH, GnuPG, 1Password |
| `modules/hardware/` | Shared disk support, Apple Silicon platform and installers |
| `services/<name>/` | Source and tests of daemons and web apps that modules run on a host (Python services, catalogs), with the app's Authentik blueprint |
| `tools/<name>/` | Source and tests of command-line tools installed on workstations (Chrome tab bridge, Forgejo API) |
| `scripts/`, `tests/` | Operator scripts run from a checkout (deploy, switch, hardware import, Asterion's tethered boot), and their tests |
| `packages/<name>/` | Package recipes, overrides and their patches, outside automatic loading; a buildable package's entry point is `package.nix` |

Put reusable roles or configurable services in `den.aspects.<capability>`.
Use the appropriate class (`nixos`, `darwin` or `homeManager`) and compose
dependencies with `includes`. For example, Nook and Atlas select the same
nginx policy. The database backup aspects accept distinct reader and pull
settings. Keep machine-specific values, secret bindings and device paths
in `flake.modules.nixos.<host>-local` or a hardware module. A feature can
contribute settings directly to `flake.modules.homeManager.lisa-vega-local`
without becoming a reusable aspect. The class modules merge through
flake-parts. The Den host and user declarations select them explicitly.
In a feature directory, put reusable behavior in `default.nix`, host bindings
in `<host>.nix` and tests alongside them. For example, see
[`deployment/comin`](modules/deployment/comin/) and [`services/matrix`](modules/services/matrix/).

`just diagram nook` or `just diagram lisa@vega` emits a Mermaid graph of
resolved capabilities. `just features nook` lists direct contributions,
including local settings. Use `just features server`, `just features lisa home`
and `just features workstation home` to inspect specific capabilities.
`flake.modules` retains the public class modules. The optional local gateway
`lisa-proxy` is exercised by `checks.lisa-proxy-profile` and selected by no
current home.

Inputs are [tack](https://github.com/manic-systems/tack) pins in
`.tack/pins.toml`. `just update [NAME...]` relocks `.tack/pins.lock.json`, and
`just tack ...` runs any other tack command, such as `freeze`, `look -v` or
`undo`. `flake.nix` has no flake inputs: it imports the pins through the tack
resolver in `.tack/default.nix` and loads `modules/` directly.
Run `just prepare` before raw build commands on a new store or after GC.
The deployment recipes, CI and pull services materialize patched trees for you.
`checks.tack-pins` fails on a pin that no module references. `modules/security/agenix/_secrets.nix` is the standalone
agenix CLI entry point and reads the flake's `agenixRules` output. The
underscore keeps it out of automatic loading. The `dendritic` and `profiles`
checks enforce top-level feature boundaries and module-class safety.
`checks.nook-wiring` (`modules/hosts/nook/wiring-test.nix`) checks the links
between Nook's features: every served name is on its virtual host's certificate,
every public name is in DynDNS, and the gateway's users share its address.

Secret recipients live in `modules/security/agenix/recipients.nix`, and the
encrypted files under `modules/security/agenix/secrets/`: `secrets/<host>/`
holds secrets that only that host decrypts and `secrets/shared/` those that
several hosts decrypt; each is encrypted for Lisa and exactly its reading hosts.
`checks.agenix-rules` checks the rules against the hosts' configurations and
each file's age header: SSH recipients by key tag, age recipients by count,
since an X25519 stanza does not name its key. Change recipients with `just
secret-rekey`. Narrowing recipients does not revoke access to older revisions in
Git; rotate the credential itself when a former recipient must lose access.

CI targets come from the installer and `modules/deployment/deploy-rs.nix`.
The CI module maps them to native runners without evaluating host builds.
Each host job handles its toplevel and deploy-rs checks together. Evaluation
fails if a listed check does not exist.

Vega and Nook build Home Manager with the host. Their `ciChecks.<system>`
jobs evaluate the standalone activation derivations without building them.
Asterion's system build is private, so `ciChecks.aarch64-linux` still builds
its standalone home. All three `homeConfigurations` and `checks.<system>."home-…"`
outputs remain available for explicit builds and local flake checks.

The per-system jobs also build the remaining checks and dev shell. NixOS VM
tests run in `ciVmTests.x86_64-linux` on the KVM-capable runner. A VM test on
any other platform fails evaluation. Only the build jobs allow import from
derivation. To reproduce the checks locally, run

```sh
nix build .#ciChecks.aarch64-darwin   # or x86_64-linux / aarch64-linux
nix build .#ciVmTests.x86_64-linux    # needs a builder with kvm and nixos-test
```

`checks.lint` runs alejandra, deadnix and statix (configured in `statix.toml`)
over `modules/` and `packages/`, shellcheck over the repository's shell scripts,
ruff (`ruff.toml`) over its Python and actionlint over the workflows; only the
vendored pstack skills are excluded.
`nix fmt -- modules packages` formats the Nix.
The dev shell's pre-commit hooks run alejandra on the same paths and nil. `checks.script-tests` runs the Python tests in
`tests/` against `scripts/`, the Justfile, `.envrc` and the CI build script.

Tests sit beside what they cover, and each runs from a flake check: service
suites in `services/<name>/test_*.py`, tool suites in `tools/<name>/tests/` (run
by the package build), tests of a module's own helper beside it under `modules/`
(such as `modules/security/agenix/test_check_recipients.py`), NixOS VM and
fixture tests in `modules/**/<subject>-test.nix` (a helper's own fixture check,
such as `modules/flake/runtime-source.nix`, stays in the helper's module), and
tests of `scripts/`, the Justfile, `.envrc` and the CI build script in `tests/`,
run by `checks.script-tests`. Python tests are `test_*.py` files beside their
subject; tools and Nixvim keep theirs in a `tests/` directory, and a package's
own test inputs keep its language's names (`test-*.py`, `test-*.cjs`,
`test-*.mjs`). A single-file helper that one module runs (a script, fixture or
certificate) sits beside that module. A few packages keep build inputs that are
not recipes: `asterion-gpu/default.nix` assembles Asterion's GPU boot chain from
the `asterion-gpu-*` recipes, and `java4shell` and `node2shell` hold the patches
and test inputs their modules read.

Hardware regeneration writes `modules/hosts/<host>/hardware.nix`. Save the target's
`nixos-generate-config --show-hardware-config` output locally, then run
`just hardware-config nook /path/to/hardware-configuration.nix` and review it.
The helper wraps the generated configuration in `flake.modules.nixos.<host>-hardware`.

### Adding things

Each kind of addition touches these places:

- **Host** — declare `den.hosts.<system>.<host>` in
  `modules/hosts/<host>/default.nix`. Select aspects and hardware, declare
  users and add `network.<host>` for reachable machines. Set `deploy.enable`
  only for deploy-rs recovery. The SSH login defaults to the network login. For NixOS create
  `modules/hosts/<host>/hardware.nix` declaring `flake.modules.nixos.<host>-hardware`.
  `just hardware-config <host> <file>` then
  refreshes it from generated output. Add the host key to
  `modules/security/agenix/pubkeys.nix` before it reads secrets. A workstation's
  user selects `lisa` and `workstation`. nixd completes Home Manager
  options from one home per platform (`modules/development/nixd.nix`); change
  that mapping only if a second home on the same platform needs its own.
- **Service:** add `modules/services/<feature>/` binding `flake.modules.nixos.<host>-local`
  (`server.nix`, plus `auth.nix` for its Authentik pieces). Application code and
  its tests go in `services/<name>/`, test-only helpers and fixtures named
  `test_*` too; the module runs the service from `flake.lib.runtimeSource`,
  which leaves out every `test_*` file, notes and `authentik.yaml`, and a check
  in the module runs the tests. A VM test is
  `modules/services/<feature>/<subject>-test.nix`. A fixed Authentik blueprint
  sits beside the application source when there is any, otherwise beside
  `auth.nix`; one built from Nix values is written inline in `auth.nix`.
- **Package:** add `packages/<name>/package.nix` and expose it from the feature
  that uses it, through an overlay or `pkgs.callPackage`.
- **Secret:** add a rule to `modules/security/agenix/recipients.nix` under
  `secrets/<host>/` (one reader) or `secrets/shared/` (several), create it with
  `just secret-edit`, and declare it in the consuming host's `age.secrets`;
  `checks.agenix-rules` fails until rule, file and declaration match.

## Package lookup

The shared shell composition installs `nix-locate` and comma (`,`), backed by the
locked [nix-index-database](https://github.com/nix-community/nix-index-database)
input. No local database generation is needed. Bash, Zsh, and enabled Nushell
sessions suggest packages when a command is missing.

```sh
nix-locate --whole-name bin/dig
, --print-packages dig
, dig example.org
```

The database follows upstream's nixos-unstable package index; a result can differ
from Forge's pinned Nixpkgs master revision. Update it with
`just update nix-index-database` and apply the configuration normally.

## Git authentication

On Vega, Home Manager configures GitHub and Gist to use `gh auth git-credential`.
For `git.bylisa.dev`, Git uses the login stored by `fj`. Since forgejo-cli 0.7
has no Git credential-helper command, a small adapter lets `fj` refresh its
OAuth login before reading the saved token. Tokens stay in each CLI's own store.

After applying this configuration, sign in with the CLIs if needed:

```sh
gh auth login --hostname github.com
fj --host https://git.bylisa.dev auth login
forgejo-api user
forgejo-api repos/Lisa/STSTP-Controller
```

For writes, pass `-X POST` (or another method) and `-d '{"name":"example"}'`;
`-d -` reads JSON from stdin. `forgejo-api` gets its credential through Git too.
A permission error does not discard the saved login or automatically open another
sign-in window.

## Atlas honeypots

`modules/services/honeypot.nix` imports the public
[`nix-honeypot`](https://github.com/LisaScheers/nix-honeypot) flake and enables
SSH, HTTP, FTP and Redis decoys on Atlas. Their TCP ports are 2223, 8080, 2121
and 6380 respectively, opened by the NixOS firewall. The SSH and Redis overrides
avoid Forgejo SSH on 2222 and Authentik Redis on 6379. Administrative SSH keeps
its existing configuration.

The decoys capture credentials and application payloads in private, rotated
JSONL files under `/var/log/honeypot`. Run `sudo honeypot-report` on Atlas for
connection counts, source addresses and event summaries. Captured commands use
inert responses; they never execute on the host. The default limits are 256 KiB
of payload per connection, a 120-second session lifetime and approximately
128 MiB of retained logs. Copy evidence before rotation for longer retention.

## Deployment

Read [the rollout and recovery procedure](docs/releases.md) first.
During migration Atlas's installed updater still follows main. Hold it
before merging. After cutover, only an approved, fully validated promotion
advances `forge-release`. Asterion stays offline, Nook follows with Comin,
and Atlas uses its guarded timer. Vega stays local and manual.

For explicitly approved manual recovery use the pinned deploy-rs app via
these single-host recipes. A switch or test on a Comin host leaves a
persistent hold. Verify the release and recovery state before resuming.

```sh
just deploy-build nook
just deploy nook dry
just deploy nook test
just deploy nook
```

Use the same commands for Atlas. Its recipe also coordinates with the Atlas
auto-updater; the [Atlas guide](docs/atlas.md) covers that, the updater's
configuration and recovery, and database maintenance.

To reuse an authenticated SSH connection, start an SSH control master yourself
and set `FORGE_DEPLOY_SSH_CONTROL` to its socket path (no whitespace; deploy-rs
splits its SSH options on spaces). The recipe then runs its Atlas commands and
the activation through that socket; nothing in the repository sets it.

Forgejo, Home Assistant and Sonarr come from the system Nixpkgs pin. The daily
lock workflow advances every pin that is not frozen. Hold one with
`just tack freeze <pin>`, advance it later with `just update <pin>` (it stays
frozen at the new revision) and release it with `just tack unfreeze <pin>`.

Every active Den host gets a native closure check and CI job. Only active hosts
with `deploy.enable = true` get a deploy-rs node. Lyra has `active = false`,
so its configuration remains available for an explicit build with
`nix build --no-link .#darwinConfigurations.lyra.system` after `just prepare`.
For a deploy-rs node, override `deploy.sshUser`,
`deploy.hostname` or `deploy.interactiveSudo` on the host when needed.
The platform comes from
the host's own configuration and selects the deploy-rs activation, the `<host>`
and `deploy-*-<host>` checks, the host's CI job and the `deploySystems` output
the recipe reads. The recipe builds the host closure plus host-specific
deploy-rs schema and activation checks before it opens the deployment
connection. Nix may still use the remote builders declared by this flake during
that build. The recipe then passes `--skip-checks` to deploy-rs, which would
otherwise run the whole flake check; CI already builds every flake check. Do not
use `--skip-checks` without those targeted builds.

Asterion also supports manual remote deployment from Vega:

```sh
just deploy-build asterion
just deploy asterion dry
just deploy asterion test
just deploy asterion
```

Its deploy-rs node connects as `root` to the SSH hostname `asterion`, using the
existing Vega management key authorized by its configuration. Configure that
hostname and file key in your SSH client and confirm `ssh root@asterion true`
works first; disable the SSH agent for this file key. An `aarch64-linux` builder
is required. Reboot after kernel, GPU driver, Mesa or boot firmware changes;
see the [Asterion guide](docs/asterion.md).

### Rotating the Nook builder key

Vega reaches Nook's `nix-remote-builder` account with
`modules/security/agenix/secrets/vega/home-server-builder-ssh-key.age`, encrypted
for Lisa and Vega only.
Nook authorizes exactly one public key, in `modules/hosts/nook/users.nix`, so a
one-sided switch stops Vega's remote builds. After replacing both halves, build
both closures while the old key still works, switch them in one window, and
confirm the connection:

```sh
just deploy-build nook
just deploy-build vega
just deploy nook
just switch                     # on Vega; opens Apple Terminal
```

Wait until that Terminal window prints `Vega switched successfully.`, then
confirm Vega's new key reaches Nook:

```sh
sudo ssh nook-builder true      # uses /etc/nix/nook-builder
```

Vega and Asterion also support local manual switches. On either host, run:

```sh
just switch
```

On Asterion, this runs `sudo nixos-rebuild switch` using this checkout in the
current terminal. Reboot after kernel, GPU driver, Mesa or boot firmware changes;
see the [Asterion guide](docs/asterion.md).

On Vega, this builds Vega from this checkout in the current terminal, so build
errors appear there. After a successful build it opens Apple Terminal to activate.
Enter your sudo password or use Touch ID there. The command in Zed returns when
Terminal opens. The Terminal window stays open as a shell afterwards, so the
activation result and any errors remain visible.

If prompted, enable **Terminal** in **System Settings → Privacy & Security →
App Management**, then rerun `just switch`. Nix-built Zed Nightly can change its
code-signing identity after updates, invalidating its macOS permissions. Running
activation in Apple's signed Terminal keeps that permission independent of Zed.
Directly running `sudo darwin-rebuild switch` inside Zed still uses Zed's permission.

For Nix cleanup on Vega, run `just clean`. This opens Apple Terminal and runs
`sudo nix-collect-garbage --store local -d`, deleting old profile generations and
collecting unused store paths. Enter your sudo password or use Touch ID there;
the cleanup result appears in Terminal. No rebuild is needed to use this command.
If cleanup fails with `chmod '…app': Operation not permitted`, enable Terminal
under **System Settings → Privacy & Security → App Management** and rerun it.
The explicit local store keeps cleanup under Terminal's app permission rather
than forwarding it to the background Nix daemon. Vega's Lix defaults to the
daemon even under sudo, so the original `sudo nix-collect-garbage -d` can fail
on protected app bundles even inside Terminal with App Management enabled.

Vega's optional deploy-rs node points to `localhost` and uses interactive sudo.
Bootstrap its SSH configuration once, then build and deploy it:

```sh
just vega-bootstrap
ssh -o BatchMode=yes localhost true
just deploy-build vega
just deploy vega
```

`just vega-bootstrap` opens the same Terminal switch command. The deploy-rs path
uses SSH instead; nix-darwin requires **Allow full disk access for remote users**
under **System Settings → General → Sharing → Remote Login** for app updates over
SSH. `just switch` uses the local graphical session and needs no SSH setup.

Do not use deploy-rs dry, test, or boot modes for Vega. The nix-darwin activator
in the pinned deploy-rs revision does not implement those modes as real
activations.

Keep console access available for the first deploy-rs activation on every host.
The generation installed before deploy-rs does not contain its rollback wrapper.
Later activations use automatic and connection-confirmed rollback with a
10-minute activation timeout and a 60-second confirmation timeout.

## Continuous integration

GitHub Actions updates `.tack/pins.lock.json` daily at 00:00 UTC and opens or refreshes an
update PR. The repository must allow GitHub Actions to create pull requests
(Settings → Actions → General → Workflow permissions).

The `FLAKE_INPUTS_TOKEN` Actions secret supplies Nix with GitHub read access to
the private `LisaScheers/comic-code-fonts` input for builds and lock updates.
Fork pull requests do not receive this secret and cannot build the private input.

The update workflow builds the PR's exact commit directly, because PRs created
with `GITHUB_TOKEN` do not trigger other workflows. Its PR body links to the build
results. The same build workflow runs for ordinary PRs, pushes to `main`, and
manual runs.

Both workflows use Lix, matching the hosts and preserving the tarball revision
URLs in Lix-generated lock files. Upstream Nix 2.35 rejects those URLs during
configuration evaluation.

The `ciMatrix` output covers host configurations, both Asterion installers,
per-system checks and VM tests on native Linux or macOS runners. Lock-file
changes are disabled. The offline Asterion system and deploy-rs checks are
evaluated on every run and built only by an explicit private dispatch. CI does not
activate systems directly. The separate **Promote Forge** workflow repeats
validation for an exact main SHA and requires a separate owner approval after CI to
advance the protected ref. Asterion requires a private calibration archive on
its reviewed ARM job. See [release prerequisites](docs/releases.md#trust-boundary-and-initial-setup).

To stay within [GitHub's six-hour job limit](https://docs.github.com/en/actions/reference/limits),
Vega uses three successive macOS runners. Each stage has its own time budget.

1. `zed-deps` prepares Zed Nightly's pinned Cargo dependencies.
2. `zed-app` restores the exact application or builds it from source with
   those dependencies. It saves the finished editor before Vega starts.
3. The required Vega job imports Zed and builds the full system, including
   Aurora Viewer and the deploy-rs checks.

Each handoff uses the current run's artifact ID, checks the download digest
and verifies the imported Nix output path. A missing or mismatched required
artifact fails validation. Retry the failed job while its upstream artifacts
are available. After three days, rerun the full workflow.

The GitHub caches hold public Nix exports keyed by exact output path.
A miss, failed restore or checksum mismatch falls back to the normal build.
Delete a corrupt immutable entry under **Actions → Caches** if the fallback repeats.

Pushes to `main` populate the cache used by release validation. Same-repository
PRs can also save entries in [GitHub's isolated PR scope](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching#restrictions-for-accessing-a-cache).
Scheduled lock updates and promotion only read the cache. The checksum detects
corruption. Cache isolation controls which writers are trusted.

Vega saves Aurora Viewer after a successful system build. Local builds
use the same derivations directly.
After [Attic setup](docs/attic.md), signed downloads from Atlas replace
the GitHub caches for both applications. Only a protected
main push can publish applications from CI to Attic.

## Further documentation

| Guide | Covers |
| --- | --- |
| [Atlas](docs/atlas.md) | Atlas deploys, its auto-updater and database maintenance |
| [Asterion](docs/asterion.md), [live installer](docs/asterion-live.md) | The Asahi MacBook Pro install, desktop and RAM-booted installer |
| [Aurora Viewer](docs/aurora-viewer.md) | Vega's source-built Second Life viewer and its Metal port |
| [Coding agents](docs/agents.md), [skills](docs/skills.md), [decisions](docs/decisions.md) | Agent clients, shared instructions, skills, MCP servers and permissions; the generated skill list; why the setup is the way it is |
| [AI gateway](docs/ai-usage.md) | The shared CLIProxy gateway, what it captures, and token capture |
| [Cognee](docs/cognee.md) | Cognee on Nook, its MCP endpoint and its encrypted backup |
| [Home dashboard](docs/home-dashboard.md), [home media](docs/home-media.md) | Atlas's service launcher, private deployment history collected by Nook and media access |
| [Home Assistant](docs/home-assistant.md) | Nook's Home Assistant integrations, including the Google Nest setup |
| [Minecraft](docs/minecraft.md) | The Nook worlds and Atlas proxy |
| [Gotify](docs/gotify.md), [Uptime Kuma](docs/uptime-kuma.md) | Notifications and monitoring |
| [Certificate trust](docs/certificate-trust.md) | The eMudhra root mitigation |
| [nixd](docs/nixd.md), [Nixvim](docs/nixvim.md) | Editor and language-server setup |
| [REA](docs/rea.md) | Reverse-engineering tooling |
| [Matrix after SEC-Hive](docs/sec-hive-matrix.md) | What Atlas keeps after the SEC-Hive removal, and the check for it |
| [Package audit](docs/package-audit.md) | Dated record of pin and patch decisions |
| History: [AI gateway cutover](docs/history/ai-gateway-cutover.md), [Cognee rollout](docs/history/cognee-rollout.md), [Codex tool output](docs/history/codex-tool-output.md) | Dated rollout and incident records, kept out of the guides |

## References

1. Module classes use [hercules-ci/flake-parts](https://github.com/hercules-ci/flake-parts)
2. Recursive loading uses [denful/import-tree](https://github.com/denful/import-tree)
3. Deployments use [serokell/deploy-rs](https://github.com/serokell/deploy-rs)
