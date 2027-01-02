{
  # nix-darwin applies launchd.user.envVariables with `launchctl setenv` only
  # during activation, so a reboot drops them until the next switch.
  den.aspects.base.darwin = {
    config,
    lib,
    ...
  }: let
    commands = lib.concatStringsSep "\n" (lib.mapAttrsToList
      (name: value: "/bin/launchctl setenv ${lib.escapeShellArg name} ${lib.escapeShellArg value}")
      config.launchd.user.envVariables);
  in {
    launchd.user.agents.env-variables = lib.mkIf (config.launchd.user.envVariables != {}) {
      serviceConfig = {
        ProgramArguments = ["/bin/sh" "-c" commands];
        RunAtLoad = true;
      };
    };
  };
}
