{
  lib,
  writeShellApplication,
  nix,
  coreutils,
  util-linux,
  systemd,
  jq,
  comin,
  extraHoldPaths ? [],
  flakeHost ? "atlas",
}: let
  prepare = writeShellApplication {
    name = "forge-prepare";
    runtimeInputs = [nix jq];
    text =
      "tack_patched=${../tack-patched.nix}\n"
      + builtins.readFile ./prepare.sh;
  };
  activate = writeShellApplication {
    name = "forge-activate";
    runtimeInputs = [nix coreutils util-linux systemd];
    text =
      ''
        require_opt_in=${
          if comin
          then "yes"
          else "no"
        }
        extra_hold_paths=(${lib.escapeShellArgs extraHoldPaths})
      ''
      + builtins.readFile ./activate.sh;
  };
  rebuild = writeShellApplication {
    name = "forge-rebuild";
    runtimeInputs = [nix coreutils prepare activate];
    text =
      "flake_host=${lib.escapeShellArg flakeHost}\n"
      + builtins.readFile ./rebuild.sh;
  };
in {
  inherit prepare activate rebuild;
}
