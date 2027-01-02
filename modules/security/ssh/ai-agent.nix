# Dedicated SSH auth agent for coding agents on Vega. Private keys remain in
# 1Password and are unlocked into agent RAM once after restart (via Touch ID),
# then served without further prompts while writing structured audit logs.
{
  config,
  lib,
  ...
}: let
  remotes = config.sshRemotes;
  wrapAiBinary = final: pkg: binary:
    final.symlinkJoin {
      name = "${pkg.name}-ai-ssh-agent";
      paths = [pkg];
      nativeBuildInputs = [final.makeWrapper];
      postBuild = ''
        rm "$out/bin/${binary}"
        makeWrapper "${pkg}/bin/${binary}" "$out/bin/${binary}" \
          --run 'export SSH_AUTH_SOCK="''${XDG_STATE_HOME:-$HOME/.local/state}/ai-ssh-agent/agent.sock" FORGE_AI_SSH_AGENT=1'
      '';
      meta = pkg.meta or {};
    };
in {
  overlays.ai-ssh-agent = final: _prev: {
    ai-ssh-agent = final.callPackage ../../../packages/ai-ssh-agent/package.nix {};
  };

  # Runs after antigravity-cli in alphabetical overlay composition so CLI agents
  # without native env settings (agy, grok, muse) inherit the AI SSH agent socket
  # while keeping pkgs.<name> identical for agent-policy checks.
  overlays.ssh-ai-agent-wrappers = final: prev:
    lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
      antigravity-cli = wrapAiBinary final prev.antigravity-cli "agy";
      grok-build = wrapAiBinary final prev.grok-build "grok";
      muse-code = wrapAiBinary final prev.muse-code "muse";
    };

  perSystem = {pkgs, ...}: {
    packages.ai-ssh-agent = pkgs.ai-ssh-agent;
    checks.ai-ssh-agent = pkgs.ai-ssh-agent;
  };

  flake.modules.homeManager.lisa-vega-local = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.forge.ai-ssh-agent;
    home = config.home.homeDirectory;
    keyModule = lib.types.submodule {
      options = {
        name = lib.mkOption {
          type = lib.types.str;
          description = "Short label for the key in status output and audit logs.";
        };
        opItemId = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "1Password item UUID for the SSH key.";
        };
        opVault = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Optional 1Password vault name or UUID.";
        };
        opAccount = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Optional 1Password account shorthand or UUID.";
        };
        opRef = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Optional 1Password secret reference (op://...) instead of opItemId.";
        };
        publicKey = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Optional OpenSSH public key string to advertise and verify before first unlock.";
        };
        publicKeyFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Optional path to an OpenSSH .pub file to advertise and verify before first unlock.";
        };
        gitSigning = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Whether this key is used for Git commit signing in AI agent sessions.";
        };
      };
    };
    renderKey = key:
      {
        inherit (key) name;
        git_signing = key.gitSigning;
      }
      // lib.optionalAttrs (key.opItemId != null) {op_item_id = key.opItemId;}
      // lib.optionalAttrs (key.opVault != null) {op_vault = key.opVault;}
      // lib.optionalAttrs (key.opAccount != null) {op_account = key.opAccount;}
      // lib.optionalAttrs (key.opRef != null) {op_ref = key.opRef;}
      // lib.optionalAttrs (key.publicKey != null) {public_key = key.publicKey;}
      // lib.optionalAttrs (key.publicKeyFile != null) {public_key_file = key.publicKeyFile;};
    # Re-apply AI SSH_AUTH_SOCK after hm-session-vars.sh sets 1Password's socket,
    # so AI agent shells (including T3 Code's Antigravity ACP) never fall back.
    shellHook = ''
      if [ -n "''${FORGE_AI_SSH_AGENT:-}''${ANTIGRAVITY_AGENT:-}''${T3_ACP_MCP_ENDPOINT:-}''${CLAUDECODE:-}" ]; then
        export SSH_AUTH_SOCK=${lib.escapeShellArg cfg.socketPath}
      fi
    '';
    sshMatchExec = ''test "$SSH_AUTH_SOCK" = "${cfg.socketPath}" -o -n "$FORGE_AI_SSH_AGENT$ANTIGRAVITY_AGENT$T3_ACP_MCP_ENDPOINT$CLAUDECODE"'';
  in {
    options.forge.ai-ssh-agent = {
      enable = lib.mkEnableOption "dedicated SSH auth agent for AI coding agents" // {default = true;};
      socketPath = lib.mkOption {
        type = lib.types.str;
        default = "${config.xdg.stateHome}/ai-ssh-agent/agent.sock";
        description = "Unix domain socket path for the AI SSH agent.";
      };
      auditLogPath = lib.mkOption {
        type = lib.types.str;
        default = "${home}/Library/Logs/ai-ssh-agent/audit.jsonl";
        description = "Structured JSONL audit log path.";
      };
      unlockCooldownSeconds = lib.mkOption {
        type = lib.types.ints.positive;
        default = 15;
        description = "Cooldown after a failed or cancelled Touch ID unlock before auto-retrying.";
      };
      requireLocalAuth = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Run an explicit macOS LocalAuthentication Touch ID check before calling op (off by default so 1Password's own Touch ID prompt is not duplicated).";
      };
      keys = lib.mkOption {
        type = lib.types.listOf keyModule;
        default = [
          {
            name = "ai-agent";
            opItemId = "vbx45j7yaxfrios7szhe4otqdq";
            publicKeyFile = "${home}/.ssh/ai-agent.pub";
            gitSigning = true;
          }
        ];
        description = "Dedicated SSH keys loaded from 1Password into the AI SSH agent on unlock.";
      };
    };

    config = lib.mkIf cfg.enable {
      home.packages = [pkgs.ai-ssh-agent];

      xdg.configFile."ai-ssh-agent/config.json".text = builtins.toJSON {
        socket_path = cfg.socketPath;
        audit_log_path = cfg.auditLogPath;
        unlock_cooldown_seconds = cfg.unlockCooldownSeconds;
        require_local_auth = cfg.requireLocalAuth;
        fallback_git_ssh_program = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
        keys = map renderKey cfg.keys;
      };

      launchd.agents.ai-ssh-agent = {
        enable = true;
        config = {
          ProgramArguments = [
            "${pkgs.ai-ssh-agent}/bin/ai-ssh-agent"
            "--config"
            "${config.xdg.configHome}/ai-ssh-agent/config.json"
            "serve"
          ];
          RunAtLoad = true;
          KeepAlive = true;
          LimitLoadToSessionType = "Aqua";
          ProcessType = "Background";
          EnvironmentVariables = {
            HOME = home;
            XDG_CONFIG_HOME = config.xdg.configHome;
            XDG_STATE_HOME = config.xdg.stateHome;
            PATH = "${pkgs._1password-cli}/bin:${pkgs.openssh}/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          };
          StandardOutPath = "${home}/Library/Logs/ai-ssh-agent.log";
          StandardErrorPath = "${home}/Library/Logs/ai-ssh-agent.log";
        };
      };

      # Route Git commit signing through ai-ssh-agent inside AI sessions and
      # transparently delegate to 1Password (op-ssh-sign) in personal sessions.
      programs.git.settings.gpg.ssh.program = "${pkgs.ai-ssh-agent}/bin/ai-ssh-agent-git-sign";

      # First-match-wins block: inside AI sessions, override per-host 1Password
      # IdentityAgent and IdentitiesOnly so SSH uses only the AI SSH agent.
      programs.ssh.settings."ai-ssh-agent" = lib.hm.dag.entryBefore (builtins.attrNames remotes ++ ["codeberg.org" "localhost"]) {
        header = ''Match exec "${lib.replaceStrings ["\""] ["\\\""] sshMatchExec}"'';
        IdentityAgent = cfg.socketPath;
        IdentitiesOnly = false;
      };

      programs.claude-code.settings.env = {
        SSH_AUTH_SOCK = cfg.socketPath;
        FORGE_AI_SSH_AGENT = "1";
      };

      programs.codex.settings.shell_environment_policy.set = {
        SSH_AUTH_SOCK = cfg.socketPath;
        FORGE_AI_SSH_AGENT = "1";
      };

      programs.zsh.envExtra = shellHook;
      programs.zsh.profileExtra = shellHook;
      programs.bash.profileExtra = shellHook;
      programs.bash.bashrcExtra = shellHook;
    };
  };
}
