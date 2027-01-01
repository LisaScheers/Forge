# The MCP servers Lisa's agents share, declared once and rendered for each
# client. REA adds its own server in rea.nix.
{lib, ...}: let
  cognee.url = "https://cognee.local.bylisa.dev/mcp";
  # Codex replaces a whole server table when settings name it, so its extra
  # fields are merged here rather than in a second declaration.
  codexCognee =
    cognee
    // {
      startup_timeout_sec = 30;
      tool_timeout_sec = 600;
    };
  clerk = {
    enabled = true;
    url = "https://mcp.clerk.com/mcp";
  };
  webmcp = pkgs: {
    command = lib.getExe pkgs.webmcp;
    args = ["--mcp"];
  };
  # NixOS, Home Manager and nix-darwin package and option lookup; two tools.
  nixos = pkgs: {
    command = lib.getExe pkgs.mcp-nixos;
    env.FASTMCP_CHECK_FOR_UPDATES = "off";
  };
  # Codex finds these servers' tools through tool search instead of loading
  # their schemas into every session, as Claude does with ENABLE_TOOL_SEARCH.
  deferred = {omit_tools_from = ["direct"];};
in {
  flake.lib.mcp = {inherit clerk cognee codexCognee deferred nixos webmcp;};
  overlays.webmcp = final: _prev: {
    webmcp = final.callPackage ../../../packages/webmcp/package.nix {};
  };

  # Retire these workarounds when nixpkgs moves past FastMCP 3.4.7.
  overlays.mcp-nixos-python-tests = _final: prev: {
    pythonPackagesExtensions =
      prev.pythonPackagesExtensions
      ++ [
        (_pyFinal: pyPrev: {
          fastmcp = pyPrev.fastmcp.overridePythonAttrs (old: let
            test = "test_storage_data_structure";
          in
            lib.optionalAttrs (pyPrev.fastmcp.version == "3.4.7") {
              # Backport PrefectHQ/fastmcp#4437 and handle mcp_1's
              # CONNECTION_CLOSED reply for pings already in flight.
              # fastmcp-slim inherits this source and pytest imports it in-tree.
              src = prev.applyPatches {
                inherit (old) src;
                patches = [./fastmcp-ping.patch];
              };
              # Match upstream's proxy fixture. Python can reuse id(session)
              # between stateless requests while the fixture still holds its key.
              postPatch =
                (old.postPatch or "")
                + ''
                  substituteInPlace tests/server/providers/proxy/test_stateful_proxy_client.py \
                    --replace-fail 'states: dict[int, int]' 'states: dict[str, int]' \
                    --replace-fail 'key = id(context.session)' 'key = context.session_id'
                '';
              # The OAuth snapshot predates mcp_1's issuer field (nixpkgs#607352).
              disabledTests = lib.unique ((old.disabledTests or []) ++ [test]);
            });
        })
      ];
  };

  perSystem = {pkgs, ...}: {
    packages.webmcp = pkgs.webmcp;
  };

  den.aspects.lisa.homeManager = {pkgs, ...}: {
    programs = {
      mcp = {
        enable = true;
        servers = {
          clerk_mcp = clerk;
          nixos = nixos pkgs;
          webmcp = webmcp pkgs;
        };
      };

      claude-code = {
        enableMcpIntegration = true;
        mcpServers.cognee = cognee // {type = "http";};
        # Load MCP tool schemas only when a search finds them, whatever their size.
        settings.env.ENABLE_TOOL_SEARCH = "true";
      };

      codex = {
        enableMcpIntegration = true;
        settings.mcp_servers = {
          cognee = codexCognee // deferred;
          clerk_mcp = clerk // deferred;
          nixos = nixos pkgs // deferred;
          webmcp = webmcp pkgs // deferred // {startup_timeout_sec = 60;};
        };
      };
    };
  };

  # Zed's agent loads every tool schema up front and has no tool search, so it
  # gets only the two small local servers; REA's schemas alone are about
  # 950,000 tokens. Antigravity lazy-loads MCP tool schemas by default and
  # supports OAuth over Streamable HTTP, so it also gets Cognee.
  den.aspects.workstation.homeManager = {pkgs, ...}: {
    programs.zed-editor.userSettings.context_servers = {
      nixos = nixos pkgs // {args = [];};
      webmcp = webmcp pkgs;
    };
  };
}
