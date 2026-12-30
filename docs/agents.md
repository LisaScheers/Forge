# Coding agents

Lisa's coding agents are declared in Home Manager. One instruction file, one
skill set, one MCP catalog and one permission setup are each written once and
rendered into every client's own format. `checks.agent-policy` fails when a
rendered configuration drifts from those sources. [Decisions](decisions.md)
records why each part is the way it is.

## Clients by host

| Client | Hosts | Module | Model route |
| --- | --- | --- | --- |
| Claude Code | Vega, Asterion, Nook (Lisa) | `modules/development/claude-code.nix` | Anthropic, direct |
| Codex CLI and desktop app | Vega, Asterion, Nook (Lisa) | `modules/development/codex/` | OpenAI, direct |
| Codex remote control | Nook (`codex` account, disabled until its login is renewed) | `modules/development/codex/nook.nix` | OpenAI, direct |
| T3 Code (Codex, Claude, Antigravity, Grok Build, Muse drivers) | Vega | `modules/development/t3-code/` | Each driver's own route |
| Grok Build CLI (`grok`) | Vega | `modules/development/t3-code/` | xAI, direct |
| Muse Code CLI (`muse`), for T3's Muse driver | Vega | `modules/development/t3-code/` | Meta, direct |
| Antigravity CLI (`agy`) | Vega | `modules/development/antigravity.nix` | Google, direct |
| Zed agent | Vega, Asterion | `modules/development/zed/` | Codex subscription; OpenRouter for commit messages |
| GitHub Copilot CLI | Instructions and skills only | `modules/development/ai-skills/default.nix` | GitHub |

Which of these routes the gateway captures is in
[the AI gateway guide](ai-usage.md#what-is-captured).

## Where data goes

```mermaid
flowchart LR
  subgraph Vega
    claude[Claude Code]
    codex[Codex and T3's Codex driver]
    agy[Antigravity CLI]
  end
  subgraph Nook
    gateway[CLIProxy gateway]
    otel[OpenTelemetry collector]
    ch[(ClickHouse: ai_usage and otel)]
    archive[AI archive web app]
    cognee[Cognee MCP and email index]
    backup[Encrypted nightly backup]
  end
  anthropic[Anthropic]
  openai[OpenAI]
  google[Gemini subscription]

  claude -- requests --> anthropic
  codex -- requests --> openai
  agy -- requests --> google
  gateway -- full transcripts --> ch
  claude -- usage, no text --> otel
  codex -- usage, no text --> otel
  otel --> ch
  ch -- read-only --> archive
  claude & codex & agy -- recall and remember --> cognee
  cognee --> backup
```

Claude and Codex transcripts stay in their local session files, and only usage
reaches Nook live; the session files themselves reach Nook once a day as an
encrypted backup. Cognee's own model calls also go through the gateway.

## Session backup

`modules/services/session-backup/vega-to-nook.nix` backs up `~/.claude/projects`,
`~/.codex/sessions` and `~/.codex/archived_sessions` from Vega to Nook every day
at 04:45, with restic. Snapshots are deduplicated, so each day stores only what
changed, and restic keeps 14 daily, 8 weekly and 12 monthly snapshots.

- **Encrypted end to end.** The repository password is an agenix secret
  encrypted to Lisa's age key and Vega's host key; Nook holds only ciphertext.
- **Restricted SFTP path.** Vega writes as `session-backup`, whose key's forced
  command is the SFTP server in that account's directory, so it cannot run a
  shell. Inside that directory it can also read and delete files, which restic
  needs to prune old snapshots.
- **Tested.** `checks.x86_64-linux.session-backup` runs the same script between
  two VMs: first backup and restore, ciphertext only on the server, a second
  snapshot, and a key that cannot run commands.

The first run, on 2026-11-23, read 1,566 files (3.36 GiB) and stored 2.95 GiB
in under a minute; later runs store only the difference. The job logs to
`~/Library/Logs/session-backup.log`. To restore on Vega, use the key and
password agenix already decrypts there; Nook accepts only that key, and `nook`
must already be in `~/.ssh/known_hosts`, as it is after any earlier `ssh nook`. Each restore
goes to a new directory, so earlier recovery files are never overwritten:

```sh
key=/run/agenix/session-backup-key
export RESTIC_PASSWORD_FILE=/run/agenix/session-backup-password
repo=sftp:session-backup@nook:/srv/disks/projects/session-backup/repo
sftp="ssh -i $key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes session-backup@nook -s sftp"
restic -r "$repo" -o sftp.command="$sftp" snapshots
target=$(mktemp -d ~/session-restore.XXXXXX) && echo "$target"
restic -r "$repo" -o sftp.command="$sftp" restore latest --target "$target"
```

Without Vega, decrypt `modules/security/agenix/secrets/vega/session-backup-key.age`
and `session-backup-password.age` beside it with Lisa's age identity into `mktemp` files
under `umask 077`, use those paths instead, and delete them afterwards.

## Instructions and skills

Everything in this section is the exported Home Manager module
`modules.homeManager.ai-environment`; `checks.agent-policy` evaluates it in a
home with nothing else of Lisa's, so another flake can import it on its own.

`modules/development/ai-skills/AGENTS.md` is the global instruction file. Home
Manager writes it as `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`,
`~/.gemini/GEMINI.md` (Antigravity) and Copilot's instructions. This repository's
own rules for agents are in the root [AGENTS.md](../AGENTS.md).

Counts and MCP loading on Vega, rendered from Nix; `checks.agent-policy` fails
when this block no longer matches and prints the current version. [Skills](skills.md)
lists every skill with its clients and what it does, generated the same way.

<!-- catalogue:start: rendered from Nix; checks.agent-policy prints the current version when this differs -->
| Skills on Vega | Claude | Codex | Antigravity | Copilot |
| --- | ---: | ---: | ---: | ---: |
| Installed | 12 | 13 | 12 | 12 |

| MCP server | Claude | Codex | Zed | Antigravity | T3 Code |
| --- | --- | --- | --- | --- | --- |
| aurora | on demand | tool search | not installed | not installed | on demand |
| clerk_mcp | tool search | tool search | not installed | not installed | enabled |
| cognee | tool search | tool search | not installed | lazy | enabled |
| nixos | tool search | tool search | loaded at start | lazy | enabled |
| rea | on demand | tool search | not installed | not installed | on demand |
| webmcp | tool search | tool search | loaded at start | lazy | enabled |
<!-- catalogue:end -->

| Skill set | Source | Claude | Codex | Antigravity, Copilot |
| --- | --- | --- | --- | --- |
| Bundled skills | `ai-skills/skills/` (`<name>.md` or `<name>/`) | yes | yes | yes |
| `ui-sdk` ([ui-sdk.dev](https://ui-sdk.dev/)) | tack pin `ui-sdk`, `packages/core/skills/ui-sdk` | yes | yes | yes |
| Google Chrome's `modern-web-guidance` ([Modern Web Guidance](https://developer.chrome.com/docs/modern-web-guidance)) | fixed pin `modern-web-guidance` (the npm release), built by `packages/modern-web-guidance` | yes | yes | yes |
| REA's `reverse-engineer-anything` | REA package | no | yes | no |

Pinned inputs move with `.tack/pins.lock.json`, so the daily lock-update pull
request, which CI builds and Lisa merges, also brings their new revisions.

Modern Web Guidance's pin follows the npm registry rather than GitHub, because
only the npm release ships the search CLI and index with the skill text; tack
reads the published versions from the registry, so the same daily update moves
it. `packages/modern-web-guidance` points its `SKILL.md` at the CLI in the Nix
store instead of `npx -y modern-web-guidance@latest`, so it needs no network,
and the wrapper sets `DISABLE_TELEMETRY=1` unless the environment already sets
it.

Single-file bundled skills (`ai-skills/skills/<name>.md`) and directory skills
without `agents/openai.yaml` are built into `<name>/SKILL.md` plus a generated
`agents/openai.yaml` at build time; setting `disable-model-invocation: true` in
frontmatter carries `allow_implicit_invocation: false` into Codex's
`agents/openai.yaml`.
`checks.agent-policy` validates every bundled skill: its frontmatter, a name
matching its filename or directory, a description within the 1,024-character
limit, and any reference files it names. It also fails when two sets ship a
skill with the same name, which would silently replace one with the other.
[Skills](skills.md#context-budget) estimates what the skill index costs each
session.

## MCP servers

`modules/development/mcp/default.nix` declares the shared servers once: Cognee (personal
memory, OAuth through Authentik; Nook's Codex service gets it too), Clerk,
`mcp-nixos` (NixOS, Home Manager and nix-darwin package and option lookup),
webmcp (a Nix-packaged bundle, so nothing is fetched from npm at run time,
patched to listen on 127.0.0.1 only; its daemon outlives the client that starts
it, so after a switch run `nix run .#webmcp -- --quit` once from this checkout
to replace an older one), and
REA from `modules/development/rea.nix`. The catalogue above shows how each
client loads them. Zed's agent gets only `mcp-nixos` and webmcp because it loads
every tool schema up front and has no tool search. Antigravity lazy-loads MCP
tool schemas by default and supports OAuth over Streamable HTTP, so it also gets
Cognee (with a 600-second timeout). T3 Code gets the shared servers (`cognee`,
`clerk_mcp`, `nixos` and `webmcp`) enabled in its environment settings, while
`rea` and `aurora` are declared disabled so Claude and Antigravity sessions keep
their token budget and can enable them per-project or per-thread when needed
(Codex keeps its own deferred `config.toml` entries). T3 also lists
`computer-use` in `disabledAgentMcpServers` so its Codex sessions skip the Codex
app's relative-path `computer-use` entry without modifying `~/.codex/config.toml`
(`cua_repl` and `node_repl` use absolute paths and stay active). No MCP tool asks for approval, and `checks.agent-policy`
fails if one is set to. Every stdio server must run from the Nix store: the
check rejects package runners such as `npx` or `uvx`.

Neither client loads MCP tool schemas up front. Claude Code runs with
`ENABLE_TOOL_SEARCH=true`, and Codex marks every server Nix declares
`omit_tools_from = ["direct"]` (the Codex app's own `node_repl` and
`computer-use` keep the app's defaults); both find a server's tools through tool search
when a task needs them. `checks.agent-policy` and `checks.rea-codex-config` fail
if either setting goes away.

REA is the exception in Claude. Its 229 tool names alone cost Claude about 6,000
tokens per session even deferred, and few sessions reverse-engineer
anything, so Claude does not start it by default. Nix writes the same server to
`~/.claude/mcp-available/rea.json`; attach it for one session with
`claude --mcp-config ~/.claude/mcp-available/rea.json`. Codex keeps REA, since
its deferred servers cost nothing up front. `checks.agent-policy` fails if the
on-demand file and Codex's entry run different commands.

Aurora Viewer's control server follows the same pattern on Vega only:
`claude --mcp-config ~/.claude/mcp-available/aurora.json` attaches it, and
Codex keeps it behind tool search. It reaches a viewer started with
`aurora-viewer-control` ([aurora-viewer.md](aurora-viewer.md)).

What REA's exception saves, measured on Vega on 2026-11-23:

| Measurement | Size |
| --- | --- |
| REA's 229 tool schemas, from its `tools/list` result | about 3.8 MB, roughly 950,000 tokens |
| Claude's first request in a session, median of 89 sessions over 7 days | 46,446 tokens (33,835 to 80,367) |
| Codex's first request in a session, median of 22 sessions over 7 days | 28,233 tokens (22,448 to 32,109) |
| Claude probe: one "Reply with OK." session in an empty directory | 44,557 tokens (50,651 with REA attached) |
| Codex probe: the same, with every Nix-declared server deferred | 25,089 tokens |
| Claude probe without MCP servers (`--strict-mcp-config`) | 37,723 tokens |
| Codex probe without its configured MCP servers, each `enabled=false` (2026-11-24) | 25,087 tokens, against 25,338 with them |

The first request carries the system prompt, instructions, skill descriptions
and every tool schema loaded up front, so it is what each new session costs
before any work. `agent-context-baseline` measures it two ways: by default from
the session files both clients keep (`--days N`, token counts only), and with
`--probe` from one short headless session per client in an empty directory,
which isolates the setup from each project's own files. Add `--budget N` to make
the probe fail when a client starts above N tokens, for example before and after
adding a server or skill, and `--layers` to probe each client again without its
configured MCP servers (and Claude without skills). Codex merges
`-c mcp_servers={}` into its config and keeps every server, so the probe switches
each one off by name; servers that plugins add stay on. The session median predates deferring
Clerk, Cognee and webmcp in Codex; the probes were run afterwards.

The layers show where deferral still costs something. Codex's deferred servers
add about 250 tokens. Claude's MCP layer is about 6,800 tokens even deferred:
tool search still lists the name of every deferred tool, and Clerk's and the
claude.ai connectors' come to a few hundred names. With REA it was about 12,900,
which is why Claude attaches REA on demand. Claude's
skill layer was within the probes' run-to-run noise of about 2,000 tokens.
Apart from REA in Claude, both clients get the same servers;
`checks.agent-policy` fails if the sets diverge.
Repository `.mcp.json` servers do not start in Claude unless enabled
(`enableAllProjectMcpServers = false`), so a cloned repository cannot add servers
on its own.

## Claude conveniences

`modules/development/claude-code.nix` adds three things Claude Code does not do
on its own:

- **Language servers.** nixd for Nix (with the same flake-aware settings as the
  editors, see [nixd](nixd.md)), Ruff for Python, `typescript-language-server`
  for TypeScript and JavaScript, and `bash-language-server` for shell scripts,
  so Claude sees diagnostics and can jump to definitions after an edit.
- **Status line.** Model and effort, context used, and the five-hour and weekly
  plan limits, for example `Opus 5.5 high · context 23% · 5h 41% · week 12%`.
  Codex's TUI footer shows the same through `tui.status_line`.
- **File picker.** The `@` file picker runs `fd` and `fzf` over the project,
  hidden files included and `.git` excluded, so `@comp butt` finds
  `src/components/Button.tsx`.

`checks.agent-policy` runs that file query and feeds the status line sample
input, including one where Claude has not reported context use yet.

## Permissions

Lisa runs every agent with full access, by choice since 2026-11-23: no sandbox
and no approval prompts. `modules/development/agent-policy.nix` sets this in
each client's own format, and `checks.agent-policy` fails if a client starts to
sandbox or ask again.

| Client | Setting |
| --- | --- |
| Claude Code | `permissions.defaultMode = "bypassPermissions"`, no ask rules, no hooks, no bypass warning |
| Codex | `sandbox_mode = "danger-full-access"`, `approval_policy = "never"`, no rules or hooks |
| Zed | every tool allowed, unsandboxed |
| Antigravity CLI | no ask rules, access outside the workspace allowed |
| MCP servers | no approval prompts in either client |

Two limits remain, neither of which asks anything:

- **Credentials.** Claude's Read tool cannot open SSH private keys, the age
  identity, Codex's login, the gateway client key or `/run/agenix`.
- **Nesting.** `CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH=1` keeps subagents from
  starting their own, AGENTS.md's no-nested-delegation rule.

AGENTS.md still tells agents to get Lisa's explicit approval in chat before
deploying, switching a daily driver, deleting memory or writing to an outside
service; nothing in the clients enforces it.

Claude's own auto memory is off, as Codex's memories are: Cognee holds memory
across sessions, and AGENTS.md says when to use it. Neither client checks for
its own updates; Nix installs both.

## What this does not protect against

With full access, nothing stands between an agent and Lisa's account except
its instructions:

- **Any command runs.** Deploys, switches, `git push`, deletions and
  third-party writes run without a prompt, in every client.
- **Shell reads.** Claude's Read deny rules stop only its Read tool; a shell
  command such as `cat ~/.config/sops/age/keys.txt` still works, in Claude and in
  Codex.
- **Network.** Every client keeps network access, so a prompt injection that gets
  a command to run can send what that command can read.

## SSH authentication agent

On Vega, coding agents do not share Lisa's 1Password SSH agent. `modules/security/ssh/ai-agent.nix`
runs `ai-ssh-agent` (`tools/ai-ssh-agent/`) as a `launchd` user agent listening on
`~/.local/state/ai-ssh-agent/agent.sock`.

- **Touch ID once per restart.** Private keys stay in 1Password (item UUID
  `vbx45j7yaxfrios7szhe4otqdq` by default, configured via `forge.ai-ssh-agent.keys`).
  After the daemon starts or restarts, the first signing request (or `ai-ssh-agent unlock`)
  loads the key(s) into RAM via 1Password's Touch ID prompt; every later SSH auth or Git
  commit signature runs without prompts until restart or `ai-ssh-agent lock`. A 15-second
  cooldown after a cancelled unlock stops retrying agents from spamming Touch ID dialogs.
- **Scoped routing.** Claude Code, Codex, Antigravity CLI (`agy`), Grok (`grok`), Muse (`muse`),
  and T3 Code's Antigravity ACP shells route `SSH_AUTH_SOCK`, `~/.ssh/config` (`Match exec`),
  and Git commit signing (`ai-ssh-agent-git-sign`) to `ai-ssh-agent`. Lisa's interactive shells
  and personal commits keep using 1Password (`op-ssh-sign`) and her personal keys.
- **Audit logs.** Every identity list, session bind (remote host key fingerprint), SSH userauth,
  Git `sshsig` commit signature, unlock, lock, and rejected `ssh-add` mutation is written to
  `~/Library/Logs/ai-ssh-agent/audit.jsonl` with caller PID, process ancestry, inferred AI actor,
  and command line. Inspect with `ai-ssh-agent logs` (`-f` to follow) and `ai-ssh-agent status`.

## Mutable settings

Claude Code, Codex, Antigravity, Zed and T3 Code use mutable settings. Activation merges the
declared values into the writable files, so declared keys win, and settings an
app writes for itself survive (for example, the Codex app's own `node_repl` and
`computer-use` servers, or T3 Code's per-project overrides). The merge itself never removes a key, so a later step,
`codexRetireSettings`, keeps a manifest per file of the keys Nix declared at the
last activation, in `~/.local/state/forge-agent-policy/`, and deletes the ones
Nix no longer declares from `~/.codex/config.toml`, `~/.claude/settings.json`,
Antigravity's `settings.json`, Zed's `settings.json` (where a removed MCP
server would otherwise stay in `context_servers`), and T3 Code's `settings.json`
and `client-settings.json`. That is how the old gateway provider
`model_providers.nook`, Claude's former `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB`, and
T3 Code's retired `providers` and legacy `grok` driver left
the live files. Keys the app or Lisa added were never in a manifest and stay.

`checks.agent-policy` runs Home Manager's real merge and retirement steps for the
system's own home against a stale home (the earlier sandbox, ask rules and hook,
an `npx` server, the retired gateway provider, an app-owned key and server, and
on Vega a Zed server Nix removed) and requires the full-access settings to win,
the old rules, provider and server to go, and the app-owned entries to stay.

Because those files stay writable, every activation then runs
`agent-policy-status`, which compares the live `~/.codex/config.toml` and
`~/.claude/settings.json` with the policy and warns about each difference: the
Codex sandbox and approval mode, Claude's permission mode, or a missing
credential deny rule. Run `agent-policy-status` at any time for the same report.

## Telemetry

Claude Code and Codex send usage telemetry, without prompt or response text, to
Nook's collector ([AI gateway](ai-usage.md#usage-telemetry)).

## Snapshots

`tests/agent-config/` holds a snapshot of each home's rendered agent settings:
Codex, Claude, the shared MCP servers, and on workstations Zed's agent, plus
Antigravity and T3's drivers, default models and MCP servers on Vega. Store paths appear as `<store>`, so a
Nixpkgs update alone changes nothing. `checks.agent-policy` fails when the
rendered settings differ from the snapshot, so every change to a client's
settings shows up as a diff in review. Each system's check covers the home it
builds (Vega on `aarch64-darwin`, Asterion on `aarch64-linux`, Nook on
`x86_64-linux`), because evaluating another system's home builds its catppuccin
themes during evaluation; CI runs all three. After checking the change:

```sh
nix build .#agent-config-snapshots && cp result/*.json tests/agent-config/
```

## Verification

```sh
nix build .#checks.aarch64-darwin.agent-policy
nix build '.#homeConfigurations."lisa@vega".activationPackage' --no-link
```

The first command checks the policy, MCP catalog, tool deferral, telemetry
privacy and instruction delivery for all three of Lisa's homes and Nook's Codex
service, runs the real settings merge against a stale home, tests the drift
report and the key retirement, and validates every skill. The second builds Vega's home
without activating it.
