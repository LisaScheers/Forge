# ai-ssh-agent

Dedicated SSH authentication agent for Lisa's AI coding agents on Vega.

## How it works

- Runs as a macOS `launchd` user agent (`Aqua` session) listening on `~/.local/state/ai-ssh-agent/agent.sock` (`0600`).
- Private keys stay in **1Password** (never written plaintext to disk). After agent startup or restart, the first signing request (or `ai-ssh-agent unlock`) fetches the configured key(s) from 1Password via `op` — triggering **one Touch ID prompt** — and caches them in RAM only.
- Subsequent SSH auth and Git commit signing requests succeed with **zero prompts** until the agent restarts or `ai-ssh-agent lock` is called.
- Rejects `ssh-add` mutations (`ADD_IDENTITY`, `REMOVE_IDENTITY`, `REMOVE_ALL_IDENTITIES`) and logs every attempt.
- Writes structured JSONL audit logs to `~/Library/Logs/ai-ssh-agent/audit.jsonl` (rotated at 10 MiB, keeping 5 archives), recording caller PID, inferred AI actor (`claude`, `codex`, `antigravity`, `grok`, `muse`, `t3-code`), full command line, key fingerprint, OpenSSH `session-bind@openssh.com` host key fingerprint, SSH `userauth` username/service, and Git `sshsig` namespace.

## Commands

```sh
ai-ssh-agent status            # lock state, PID, socket, audit log path, loaded keys
ai-ssh-agent unlock            # unlock keys now via Touch ID
ai-ssh-agent lock              # clear keys from RAM immediately
ai-ssh-agent pubkey            # print the AI key's OpenSSH public key
ai-ssh-agent logs -n 40        # formatted recent audit events
ai-ssh-agent logs -f           # follow live audit events
ai-ssh-agent logs --actor claude --event sign
```
