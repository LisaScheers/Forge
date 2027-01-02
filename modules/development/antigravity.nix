{inputs, ...}: {
  overlays.antigravity-cli = final: _prev: {
    antigravity-cli = inputs.antigravity-cli.packages.${final.stdenv.hostPlatform.system}.default;
  };

  flake.modules.homeManager.lisa-vega-local = {
    programs.antigravity-cli = {
      enable = true;
      mutableSettings = true;
      settings = {
        enableTelemetry = false;
        model = "Gemini 3.8 Flash (High)";
        allowNonWorkspaceAccess = true;
        permissions = {
          ask = [];
          allow = [
            "command(git worktree)"
          ];
        };
      };
    };
  };
}
