{
  config,
  lib,
  ...
}: let
  inherit (config.flake.lib.mcp) codexCognee deferred;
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
  # Nook's remote-control service passes the same Cognee server as flags.
  flake.modules.nixos.nook-local = {pkgs, ...}: {
    systemd.services.codex.serviceConfig.ExecStart = lib.escapeShellArgs (
      ["${pkgs.codex}/bin/codex"]
      ++ codexOverrides "mcp_servers.cognee" (codexCognee // deferred)
      ++ ["remote-control"]
    );
  };
}
