{
  config,
  lib,
  ...
}: {
  home.lisa-vega = {pkgs, ...}: let
    # CodexBar <= 0.86.0 fails to discover the OAuth client pair from
    # Antigravity 2.38+ ARM64 binaries (fixed upstream in
    # steipete/CodexBar@e6a9d802). Export it from the installed app to launchd.
    syncAntigravityOAuth = pkgs.writeShellApplication {
      name = "codexbar-antigravity-oauth";
      text = ''exec ${pkgs.python3}/bin/python3 -I ${./codexbar-antigravity-oauth.py} "$@"'';
    };
  in {
    launchd.agents.codexbar-antigravity-oauth = {
      enable = true;
      config = {
        ProgramArguments = [(lib.getExe syncAntigravityOAuth)];
        RunAtLoad = true;
        WatchPaths = ["/Applications/Antigravity.app/Contents/Resources/bin/language_server"];
        ProcessType = "Background";
      };
    };

    forge.mutablePreferences = {
      ".config/codexbar/config.json" = {
        settings = {
          version = 1;
          providers = [
            {
              enabled = true;
              id = "codex";
              quotaWarnings = {
                session = {
                  enabled = false;
                };
              };
            }
            {
              enabled = false;
              id = "openai";
            }
            {
              enabled = false;
              id = "azureopenai";
            }
            {
              enabled = true;
              id = "claude";
            }
            {
              enabled = false;
              id = "cursor";
            }
            {
              enabled = false;
              id = "opencode";
            }
            {
              enabled = false;
              id = "opencodego";
            }
            {
              enabled = false;
              id = "alibaba";
            }
            {
              enabled = false;
              id = "alibabatokenplan";
            }
            {
              enabled = false;
              id = "factory";
            }
            {
              enabled = false;
              id = "gemini";
            }
            {
              enabled = true;
              id = "antigravity";
              # Vega wraps `agy` in Gemini API mode through Nook's gateway, where
              # `agy usage` exits 2, so use Google OAuth directly.
              source = "oauth";
            }
            {
              enabled = true;
              id = "copilot";
            }
            {
              enabled = false;
              id = "devin";
            }
            {
              enabled = false;
              id = "zai";
            }
            {
              enabled = false;
              id = "minimax";
            }
            {
              enabled = false;
              id = "manus";
            }
            {
              enabled = false;
              id = "kimi";
            }
            {
              enabled = false;
              id = "kilo";
            }
            {
              enabled = false;
              id = "kiro";
            }
            {
              enabled = false;
              id = "vertexai";
            }
            {
              enabled = false;
              id = "augment";
            }
            {
              enabled = false;
              id = "jetbrains";
            }
            {
              enabled = false;
              id = "moonshot";
            }
            {
              enabled = false;
              id = "amp";
            }
            {
              enabled = false;
              id = "t3chat";
            }
            {
              enabled = false;
              id = "ollama";
            }
            {
              enabled = false;
              id = "synthetic";
            }
            {
              enabled = false;
              id = "warp";
            }
            {
              enabled = true;
              id = "openrouter";
            }
            {
              enabled = false;
              id = "elevenlabs";
            }
            {
              enabled = false;
              id = "windsurf";
            }
            {
              enabled = false;
              id = "zed";
            }
            {
              enabled = false;
              id = "perplexity";
            }
            {
              enabled = false;
              id = "mimo";
            }
            {
              enabled = false;
              id = "doubao";
            }
            {
              enabled = false;
              id = "sakana";
            }
            {
              enabled = false;
              id = "abacus";
            }
            {
              enabled = false;
              id = "mistral";
            }
            {
              enabled = false;
              id = "deepseek";
            }
            {
              enabled = false;
              id = "codebuff";
            }
            {
              enabled = false;
              id = "crof";
            }
            {
              enabled = false;
              id = "venice";
            }
            {
              enabled = false;
              id = "commandcode";
            }
            {
              enabled = false;
              id = "qoder";
            }
            {
              enabled = false;
              id = "stepfun";
            }
            {
              enabled = false;
              id = "bedrock";
            }
            {
              enabled = false;
              id = "grok";
            }
            {
              enabled = false;
              id = "groq";
            }
            {
              enabled = false;
              id = "llmproxy";
            }
            {
              enabled = false;
              id = "litellm";
            }
            {
              enabled = false;
              id = "deepgram";
            }
            {
              enabled = false;
              id = "poe";
            }
            {
              enabled = false;
              id = "chutes";
            }
            {
              enabled = false;
              id = "clawrouter";
            }
            {
              enabled = false;
              id = "sub2api";
            }
            {
              enabled = false;
              id = "wayfinder";
            }
            {
              enabled = false;
              id = "clinepass";
            }
            {
              enabled = false;
              id = "qwencloud";
            }
            {
              enabled = false;
              id = "fireworks";
            }
            {
              enabled = false;
              id = "deepinfra";
            }
            {
              enabled = false;
              id = "neuralwatt";
            }
            {
              enabled = false;
              id = "longcat";
            }
            {
              enabled = false;
              id = "zenmux";
            }
            {
              enabled = false;
              id = "aiand";
            }
            {
              enabled = false;
              id = "zoommate";
            }
            {
              enabled = false;
              id = "xai";
            }
            {
              enabled = false;
              id = "notion";
            }
            {
              enabled = false;
              id = "ibmbob";
            }
          ];
        };
      };
    };

    targets.darwin.defaults."com.steipete.codexbar" = {
      copilotBudgetExtrasEnabled = true;
      quotaWarningSessionThresholds = [
        50
        10
      ];
      menuBarMetricPreferences = {};
      tokenCostUsageEnabled = true;
      launchAtLogin = true;
      tokenCostUsageBucketTimeZone = "Europe/Brussels";
      menuBarShowsBrandIconWithPercent = true;
      providerStorageFootprintsEnabled = true;
      selectedMenuProvider = "codex";
      codexLocalSessionCostLedgerEnabled = true;
      costSummaryDisplayStyle = "both";
      quotaWarningOnScreenAlertEnabled = true;
      terminalApp = "ghostty";
      backgroundWorkLowPowerModePreference = "on";
      refreshAllProvidersOnMenuOpen = true;
      menuBarDisplayMode = "percent";
      refreshFrequency = "adaptiveAgentAware";
      confettiOnWeeklyLimitResetsEnabled = true;
      menuBarHidesCritters = true;
      quotaWarningNotificationsEnabled = true;
      historicalTrackingEnabled = true;
      preferredCurrencyCode = "EUR";
      quotaWarningWeeklyThresholds = [
        35
        5
      ];
      quotaWarningSessionEnabled = false;
      confettiOnSessionLimitResetsEnabled = true;
    };
  };

  perSystem = {pkgs, ...}: let
    darwinChecks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin (let
      vegaHome = config.flake.homeConfigurations."lisa@vega".config;
      oauthAgent = vegaHome.launchd.agents.codexbar-antigravity-oauth.config;
      providers = vegaHome.forge.mutablePreferences.".config/codexbar/config.json".settings.providers;
      antigravity = lib.findFirst (provider: provider.id == "antigravity") {} providers;
    in {
      codexbarOAuthAgentOk = assert lib.assertMsg (oauthAgent.RunAtLoad
        == true
        && (antigravity.source or null) == "oauth")
      "Vega's CodexBar config must export Antigravity OAuth at load and use the oauth source"; "1";
    });
  in {
    checks.codexbar-antigravity-oauth = pkgs.runCommand "codexbar-antigravity-oauth-check" ({
        nativeBuildInputs = [pkgs.python3];
        EXTRACTOR_PATH = ./codexbar-antigravity-oauth.py;
      }
      // darwinChecks) ''
      python3 -B ${./test_codexbar_antigravity_oauth.py}
      touch "$out"
    '';
  };
}
