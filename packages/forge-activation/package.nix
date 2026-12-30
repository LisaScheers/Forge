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
}: {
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
}
