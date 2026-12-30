{
  config,
  lib,
  ...
}: {
  # Selecting a Home Manager capability must never install its system
  # packages on the enclosing host. Opt into Den's explicit routing now.
  den.migrations.user-host-content.acknowledged = true;
  den.schema.user.classes = lib.mkDefault ["homeManager"];
  den.schema.host.imports = [
    ({name, ...}: {
      options.active = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Include this host and its homes in routine builds and allow configured deploy-rs access.";
      };
      options.deploy = {
        enable = lib.mkEnableOption "manual recovery through deploy-rs";
        hostname = lib.mkOption {
          type = lib.types.str;
          default = name;
        };
        sshUser = lib.mkOption {
          type = lib.types.str;
          default = config.network.${name}.ssh.user;
          defaultText = lib.literalExpression "config.network.<host>.ssh.user";
        };
        interactiveSudo = lib.mkEnableOption "prompting for sudo during activation";
      };
    })
  ];
}
