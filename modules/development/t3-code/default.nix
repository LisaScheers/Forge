{
  config,
  inputs,
  lib,
  ...
}: let
  sharedKeybindings = lib.importJSON ./keybindings.json;
  t3Home = config.flake.modules.homeManager.t3-code;
in {
  den.aspects.t3-code.homeManager = inputs.t3-code-nix.homeModules.default;
  # nix-darwin copies this into /Applications/Nix Apps as a real bundle, which
  # Spotlight and the Dock launch; Home Manager's symlinked copy opens as a folder.
  den.aspects.vega.darwin = {config, ...}: {
    environment.systemPackages = [config.home-manager.users.lisa.programs.t3code.package];
  };
  den.aspects."lisa@vega".homeManager = {
    config,
    pkgs,
    ...
  }: {
    imports = [t3Home];
    # xAI's and Meta's coding agents. T3's Grok Build driver now uses the
    # built-in `cursor` SDK driver rather than legacy `grok` ACP, while `grok`
    # stays installed for CLI use and `muse` backs T3's Muse driver (`muse login`).
    home.packages = [pkgs.grok-build pkgs.muse-code];
    # The native module manages userdata; its legacy dev profile has no option.
    forge.mutablePreferences = {
      ".t3/dev/settings.json".settings = {
        providerInstances = {
          claudeAgent = {
            driver = "claudeAgent";
            enabled = false;
          };
          codex = {
            driver = "codex";
            enabled = true;
          };
          grok = {
            driver = "grok";
            enabled = false;
          };
          opencode = {
            driver = "opencode";
            enabled = false;
          };
        };
        textGenerationModelSelection = {
          instanceId = "codex";
          model = "gpt-6-luna";
          options = [
            {
              id = "reasoningEffort";
              value = "high";
            }
            {
              id = "serviceTier";
              value = "default";
            }
          ];
        };
      };
      ".t3/dev/keybindings.json".settings = sharedKeybindings;
    };
    programs.t3code = {
      enable = true;
      channel = "nightly";
      packageVariant = "prebuilt";
      userSettings = {
        addProjectBaseDirectory = "~/Projects";
        defaultAutoPull = true;
        defaultModelSelection = {
          instanceId = "codex";
          model = "gpt-6.3-astra";
          options = [
            {
              id = "reasoningEffort";
              value = "high";
            }
            {
              id = "serviceTier";
              value = "default";
            }
            {
              id = "cyberAccessProgram";
              value = "standard";
            }
          ];
        };
        defaultProjectScripts = [
          {
            command = "direnv allow";
            icon = "play";
            id = "direnv-allow";
            name = "direnv allow";
            runOnWorktreeCreate = true;
          }
        ];
        # Codex Desktop registers `computer-use` in ~/.codex/config.toml with a
        # relative path (`./Codex Computer Use.app/...`, cwd `.`) that fails
        # with ENOENT in T3 project workspaces; `cua_repl` and `node_repl`
        # use absolute paths and work cleanly.
        disabledAgentMcpServers = ["computer-use"];
        fallbackModelSelection = {
          instanceId = "antigravity";
          model = "gemini-4-neon";
          options = [
            {
              id = "thought_level";
              value = "high";
            }
          ];
        };
        githubStarPromptDismissed = true;
        idleCompaction = "onReturn";
        offeredSourceControlProviders = {
          forgejo = true;
        };
        providerInstances = {
          antigravity = {
            config = {
              authMethod = "oauth-personal";
              # Empty uses T3's managed ACP runtime; the agy CLI has no ACP harness.
              binaryPath = "";
              customModels = [];
            };
            driver = "antigravity";
            enabled = true;
          };
          claudeAgent = {
            config = {
              # T3's Claude probe spawns without the login-shell PATH, so a bare
              # "claude" fails with ENOENT. The profile path survives generations.
              binaryPath = "${config.home.profileDirectory}/bin/claude";
              customModels = [];
              launchArgs = "";
            };
            driver = "claudeAgent";
            enabled = true;
          };
          codex = {
            accentColor = "#0891b2";
            config = {
              binaryPath = "codex";
              customModels = [];
              # Codex keeps its native provider here, not the gateway ai-proxy/clients.nix routes other clients to.
              launchArgs = "-c model_provider=\"openai\"";
            };
            driver = "codex";
            enabled = true;
          };
          # T3 retired the legacy `grok` ACP driver in favor of the built-in
          # `cursor` SDK driver (displayed as "Grok Build").
          cursor = {
            config = {
              customModels = [];
            };
            driver = "cursor";
            enabled = true;
          };
          muse = {
            config = {
              # Same login-shell PATH issue as claudeAgent above.
              binaryPath = "${config.home.profileDirectory}/bin/muse";
              customModels = [];
            };
            driver = "muse";
            enabled = true;
          };
          opencode = {
            config = {
              binaryPath = "opencode";
              customModels = [];
            };
            driver = "opencode";
            enabled = false;
          };
        };
        sourceControlWriterModelSelection = {
          instanceId = "codex";
          model = "gpt-6-luna";
          options = [
            {
              id = "reasoningEffort";
              value = "low";
            }
            {
              id = "serviceTier";
              value = "default";
            }
          ];
        };
        storageCleanup = {
          worktreeOnDelete = true;
          worktreeOnMerge = true;
          worktreeSettledAfterDays = 20;
          worktreeUnchanged = true;
        };
        usagePriceOverrides = {
          gpt-6-astra = {
            cacheReadCostPerMillionTokens = 1;
            cacheWriteCostPerMillionTokens = 12.5;
            inputCostPerMillionTokens = 10;
            outputCostPerMillionTokens = 50;
          };
        };
      };
      keybindings =
        sharedKeybindings
        ++ [
          # Nightly-only additions on top of the bindings shared with the dev profile.
          {
            command = "filePicker.toggle";
            key = "mod+p";
            when = "!terminalFocus";
          }
          {
            command = "projectSearch.toggle";
            key = "mod+shift+f";
            when = "!terminalFocus";
          }
          {
            command = "themeEditor.toggle";
            key = "mod+alt+shift+t";
          }
          {
            command = "composer.stash";
            key = "mod+s";
            when = "!terminalFocus";
          }
          {
            command = "thread.settle";
            key = "mod+shift+s";
            when = "!terminalFocus";
          }
          {
            command = "thread.pin";
            key = "mod+shift+p";
            when = "!terminalFocus";
          }
          {
            command = "thread.copyReference";
            key = "mod+shift+c";
            when = "!terminalFocus";
          }
          {
            command = "rightPanel.close";
            key = "mod+w";
            when = "!terminalFocus";
          }
        ];
      clientSettings = {
        appearanceContrast = 100;
        browserAutoShowFloatingPreview = true;
        browserDefaultAppearance = "system";
        browserDefaultViewport = {
          _tag = "fill";
        };
        browserDefaultZoomFactor = 1;
        browserLinkTarget = "system";
        browserRecordingFrameRate = 30;
        browserSearchEngine = "google";
        composerRichTextEnabled = true;
        confirmQuit = "hold";
        confirmTerminalClose = true;
        confirmThreadArchive = false;
        confirmThreadDelete = true;
        confirmThreadUnpin = false;
        diffColorScheme = "red-green";
        diffFilesCollapsed = true;
        diffIgnoreWhitespace = true;
        diffLayout = "stacked";
        environmentIdentificationMode = "dev-artwork";
        followUpBehavior = "steer";
        fontFamilyCode = "ComicCodeLigatures Nerd Font";
        fontFamilyComposer = "";
        fontFamilySans = "";
        fontFamilyTerminal = "";
        fontSizeCode = 13;
        fontSizeInterface = 15;
        fontSizePrompt = 14;
        fontSizeTerminal = 12;
        fontSmoothing = true;
        githubStarPromptDismissed = true;
        glassOpacity = 80;
        labsWarningAccepted = true;
        loadBalancingEnabled = false;
        mathRenderingEnabled = true;
        notificationMode = "notifications-and-sound";
        panelAnimationDurationMs = 0;
        proactivePanelsEnabled = false;
        pullRequestLinksOpenInApp = true;
        sendShortcut = "enter";
        showSkillsInSlashMenu = true;
        sidebarProjectGroupingMode = "repository";
        sidebarProjectSortOrder = "updated_at";
        sidebarThreadSortOrder = "updated_at";
        sidebarWorkingShelfEnabled = true;
        snapShotAnimations = true;
        snapShotEnabled = false;
        snapShotFlash = true;
        snapShotIncludeAccessibility = true;
        snapShotPlaySound = true;
        snapShotShortcut = {
          kind = "both-shift-keys";
        };
        snapShotSound = "soft-pop";
        timestampFormat = "locale";
        wordWrap = true;
      };
    };
  };
}
