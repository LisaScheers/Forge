{
  writeShellApplication,
  nix,
  coreutils,
  util-linux,
  jq,
  comin,
}: {
  prepare = writeShellApplication {
    name = "forge-prepare";
    runtimeInputs = [nix jq];
    text = builtins.readFile ./prepare.sh;
  };
  activate = writeShellApplication {
    name = "forge-activate";
    runtimeInputs = [nix coreutils util-linux];
    text =
      "require_opt_in=${
        if comin
        then "yes"
        else "no"
      }\n"
      + builtins.readFile ./activate.sh;
  };
}
