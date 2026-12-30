{
  config,
  lib,
  ...
}: let
  inherit (config.flake.lib.mcp) clerk cognee nixos webmcp;
  antigravityCognee =
    cognee
    // {
      timeoutSeconds = 600;
    };
  t3Stdio = {
    command,
    args ? [],
    env ? {},
    enabled ? true,
  }: {
    inherit enabled;
    transport = {
      type = "stdio";
      inherit command args;
      env =
        lib.mapAttrsToList (name: value: {
          inherit name value;
          sensitive = false;
        })
        env;
    };
  };
  t3Http = {
    url,
    enabled ? true,
  }: {
    inherit enabled;
    transport = {
      type = "http";
      inherit url;
      headers = [];
    };
  };
in {
  flake.modules.homeManager.lisa-vega-local = {pkgs, ...}: {
    programs.antigravity-cli.mcpServers = {
      cognee = antigravityCognee;
      nixos = nixos pkgs;
      webmcp = webmcp pkgs;
    };
    # T3 Code shares these environment MCP servers across its drivers (Codex
    # deep-merges them with its own deferred entries; Antigravity skips servers
    # already in its profile config).
    programs.t3code.userSettings.mcpServers = {
      clerk_mcp = t3Http {inherit (clerk) url;};
      cognee = t3Http {inherit (cognee) url;};
      nixos = t3Stdio (nixos pkgs);
      webmcp = t3Stdio (webmcp pkgs);
    };
  };
}
