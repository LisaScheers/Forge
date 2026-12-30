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
  antigravityCognee =
    cognee
    // {
      timeoutSeconds = 600;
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
  # Codex finds these servers' tools through tool search instead of loading
  # their schemas into every session, as Claude does with ENABLE_TOOL_SEARCH.
  deferred = {omit_tools_from = ["direct"];};
  # `codex -c` takes one dotted key per flag, with TOML values.
  codexOverrides = prefix: attrs:
    lib.concatLists (lib.mapAttrsToList (
        name: value:
          if builtins.isAttrs value
          then codexOverrides "${prefix}.${name}" value
          else ["-c" "${prefix}.${name}=${builtins.toJSON value}"]
      )
      attrs);
in {
  overlays.webmcp = final: _prev: {
    webmcp = final.callPackage ../../packages/webmcp/package.nix {};
  };

  # Temporary workaround for fastmcp 3.4.7 OAuth client snapshot test failure
  # with newer mcp_1's `issuer` field (NixOS/nixpkgs#607352). Self-retires once
  # nixpkgs updates fastmcp past 3.4.7 or disables the test upstream.
  overlays.mcp-nixos-python-tests = _final: prev: {
    pythonPackagesExtensions =
      prev.pythonPackagesExtensions
      ++ [
        (_pyFinal: pyPrev: {
          fastmcp = pyPrev.fastmcp.overridePythonAttrs (old: let
            test = "test_storage_data_structure";
          in
            prev.lib.optionalAttrs (pyPrev.fastmcp.version == "3.4.7" && !(builtins.elem test (old.disabledTests or []))) {
              disabledTests = (old.disabledTests or []) ++ [test];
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

  # Nook's remote-control service passes the same Cognee server as flags.
  flake.modules.nixos.nook-local = {pkgs, ...}: {
    systemd.services.codex.serviceConfig.ExecStart = lib.escapeShellArgs (
      ["${pkgs.codex}/bin/codex"]
      ++ codexOverrides "mcp_servers.cognee" (codexCognee // deferred)
      ++ ["remote-control"]
    );
  };
}
