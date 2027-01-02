# Forge: rules for coding agents

This flake configures Nook, Atlas, Vega and Asterion. Lyra is a future work Mac
and is currently inactive. Lisa's global instructions
still apply; this file adds what is specific to this repository. The
[README](README.md) explains the layout, and [docs/agents.md](docs/agents.md)
explains how the agents themselves are configured.

## Boundaries

- Never activate or deploy without Lisa's approval for that action: `just switch`,
  `just deploy`, `darwin-rebuild switch`, `nixos-rebuild switch`, `home-manager
  switch` and deploy-rs. The clients run without prompts, so this rule is yours to keep.
  Building a host without activating it (`just deploy-build HOST`) is allowed.
- Never decrypt, print or re-encrypt agenix secrets. New secrets go in
  `modules/security/agenix/recipients.nix`, encrypted to Lisa and exactly the
  hosts that read them.
- Nook and Atlas are production: anything that changes them needs Lisa's approval.

## Structure

- Every `.nix` file under `modules/` is a top-level flake-parts module (the
  `dendritic` check). Reserve `den.aspects` for reusable capabilities. Select
  them on Den hosts and users. Bind one-off values to class modules such as
  `flake.modules.nixos.nook-local`. Keep host conditionals out of shared modules.
- Inputs are tack pins in `.tack/pins.toml`, referenced from modules as
  `inputs.<name>`. Add or change one there (or with `just tack add`), then run
  `just update NAME` so only that pin relocks. Never edit
  `.tack/pins.lock.json` or `.tack/default.nix` by hand; tack owns them.
- Service source and tests live in `services/<name>/`, workstation tools in
  `tools/<name>/`, package recipes in `packages/<name>/`.

## Checks

Run the narrowest check that proves the change, then `just lint`:

| Change | Check |
| --- | --- |
| Agent clients, MCP, skills, instructions | `nix build .#checks.aarch64-darwin.agent-policy` |
| A home profile | `nix build '.#homeConfigurations."lisa@vega".activationPackage' --no-link` |
| A host | For Lyra use `nix build --no-link .#darwinConfigurations.lyra.system`. Otherwise use `just deploy-build HOST` (Linux builds use the configured remote builders) |
| A service under `services/` | its `checks.<system>.<name>` from the module that runs it |
| Everything on this system | `just check` |

`just fmt` formats Nix and packages. CI validates every active host and all checks.
Promotion, confirmation, changing deployment holds and enabling pull services
are deployment actions. See [the release runbook](docs/releases.md).
